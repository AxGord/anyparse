package unit.check.common.nullsafety;

import anyparse.check.common.nullsafety.DeadNullGuard;

using StringTools;

/**
 * A `switch` arm whose LABEL is spelled once per `#if` branch over one shared body is an arm of the switch like any other,
 * read through `dead-null-guard`: what its body proves holds in that arm alone. The label is raw text, so a name it spells
 * may be bound or written there, and its outer fact is gone.
 */
class DeadNullGuardCondCaseTest extends Test {

	/** The label of the arm, spelled once per branch. */
	private static final LABEL: String = "#if foo\ncase 'a', 'b':\n#else\ncase 'a':\n#end\n";

	/** The label of an arm that binds `name`. */
	private static final BINDING: String = '#if foo\ncase A(name), B(name):\n#else\ncase A(name):\n#end\n';

	/** The label of an arm whose guard writes `name`. */
	private static final WRITING: String =
		'#if foo\ncase "a", "b" if ((name = g()) == null):\n#else\ncase "a" if ((name = g()) == null):\n#end\n';

	@:pin('control')
	@:killer('M-VOCAB-RAW-LABEL-NO-ARM')
	public function testAValueSwitchArmThrowingLeavesTheNextArmAlone(): Void {
		silent(
			'return switch a { $LABEL if (name == null) throw "x"; name.length; case "p": if (name != null) throw "y"; 1; case _: 0; };'
		);
	}

	@:pin('control')
	@:killer('M-VOCAB-RAW-LABEL-NO-ARM')
	public function testAStatementSwitchArmReturningLeavesTheNextArmAlone(): Void {
		silent('switch a { $LABEL if (name == null) return 1; trace(name); case "p": if (name != null) return 2; case _: } return 0;');
	}

	@:pin('control')
	@:killer('M-VOCAB-RAW-LABEL-NO-ARM')
	public function testTheOnlyArmProvesNothingPastTheSwitch(): Void {
		silent('switch a { $LABEL if (name == null) return 1; } if (name != null) return 2; return 0;');
	}

	@:pin('guard')
	public function testARedundantGuardInsideTheArmIsReported(): Void {
		reported('switch a { $LABEL if (name == null) return 1; if (name != null) return 2; case _: } return 0;');
	}

	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-NAMES')
	public function testANameTheLabelBindsLosesItsOuterFact(): Void {
		silent('if (name == null) return 0; switch e { $BINDING if (name != null) return 2; case _: } return 1;');
	}

	/** Both arms prove a `name`, one of them its own: nothing is known of the outer one after the switch. */
	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-NO-SCOPE')
	public function testWhatTheArmProvesOfItsOwnNameStaysInTheArm(): Void {
		silent(
			'switch e { $BINDING if (name == null) return 1; trace(name); case _: if (name == null) return 1; }'
			+ ' if (name != null) return 2; return 0;'
		);
	}

	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-GUARD-WRITE')
	public function testANameTheLabelWritesLosesItsFactInALaterArm(): Void {
		silent('if (name == null) return 0; switch a { $WRITING trace(1); case "p": if (name != null) return 2; case _: } return 1;');
	}

	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-NO-WRITE')
	public function testANameTheLabelWritesLosesItsFactAroundALoop(): Void {
		silent(
			'if (name == null) return 0; while (g() != null) { if (name != null) trace(1); switch a { $WRITING'
			+ ' trace(1); case _: } } return 1;'
		);
	}

	@:pin('control')
	@:killer('M-NULLFLOW-RAW-LABEL-EVERY-NAME')
	public function testANameTheLabelDoesNotSpellKeepsItsOuterFact(): Void {
		reported('if (name == null) return 0; switch a { $LABEL if (name != null) return 2; case _: } return 1;');
	}

	/** The guard of a plain arm is a node, and what it writes is lost in a later arm the same way. */
	public function testANameAPlainGuardWritesLosesItsFactInALaterArm(): Void {
		silent(
			'if (name == null) return 0; switch a { case "a" if ((name = g()) == null): trace(1); case "p": if (name != null) return 2;'
			+ ' case _: } return 1;'
		);
	}

	/** A raw region that is no label binds nothing and writes nothing: a name it spells keeps its fact in the arm and around a loop. */
	public function testANameAnotherRawRegionSpellsKeepsItsFact(): Void {
		final region: String = '#if foo if (name.length > 0) #end g();';
		reported('if (name == null) return 0; switch a { case "a": $region if (name != null) return 2; case _: } return 1;');
		reported('if (name == null) return 0; while (g() != null) { if (name != null) return 2; $region } return 1;');
	}

	/** The braces of an always-true `if` stay when a later statement of the arm reads the name its body declares: it is the label's. */
	@:pin('control')
	@:killer('M-KEPT-BODY-LATER-READ')
	public function testABodyLocalNeverRebindsALaterReadOfTheArm(): Void {
		final block: String = '{ var b = 2; trace(b); }';
		for (label in ['#if foo\ncase A(b), B(b):\n#else\ncase A(b):\n#end\n', 'case A(b): ']) {
			assertFixed('switch e { $label @ trace(b); case _: }', block, block);
			assertFixed('switch e { $label trace(b); @ trace(a); case _: }', block, 'var b = 2; trace(b);');
		}
	}

	/** The braces go from a block of a few statements in a statement list alone, and stay when the list already binds its local. */
	public function testTheBracesOfAnotherBodyStay(): Void {
		final five: String = 'trace(1); trace(2); trace(3); trace(4); trace(5);';
		final block: String = '{ var b = 2; trace(b); }';
		assertFixed('@', '{ $five }', five);
		assertFixed('@', '{ $five trace(6); }', '{ $five trace(6); }');
		assertFixed('@', '{}', '{}');
		assertFixed('@', 'trace(1);', 'trace(1);');
		assertFixed('while (g() != null) @', block, block);
		assertFixed('final b: Int = 1; @', block, block);
	}

	/** The arm before the region ends there, so what it proves holds in neither the arm the region opens nor a later one. */
	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-LABEL', 'M-SPLICE-EXPR-TAKES-A-LABEL')
	public function testAnArmBeforeTheRegionProvesNothingInIt(): Void {
		silent('switch a { case "p": if (name == null) return 2; trace(name); $LABEL if (name != null) return 1; case _: } return 0;');
		silent('switch a { case "p": if (name == null) return 2; $LABEL final n = 1; if (name != null) return n; } return 0;');
		silent('switch a { case "p": $LABEL if (name == null) return 1; trace(name); case _: if (name != null) return 2; } return 0;');
	}

	/** A label behind a nested `#if` leads the region all the same, so the arm before it ends there too. */
	@:pin('control')
	@:killer('M-COND-LED-NESTED-BLIND')
	public function testAnArmBeforeARegionLedByANestedRegionProvesNothingInIt(): Void {
		final label: String = '#if foo\n#if bar\ncase "a", "b":\n#else\ncase "b":\n#end\n#else\ncase "a":\n#end\n';
		silent('switch a { case "p": if (name == null) return 2; trace(name); $label if (name != null) return 1; case _: } return 0;');
	}

	/** The body `body` draws no finding, and no edit. */
	private function silent(body: String): Void {
		Assert.equals(0, violations(body).length, body);
		final src: String = source(body);
		Assert.equals(src, CheckFixture.fixedSource(new DeadNullGuard(), src), body);
	}

	private function reported(body: String): Void {
		Assert.equals(1, violations(body).length, body);
	}

	private function violations(body: String): Array<Violation> {
		return CheckFixture.violationsIn(new DeadNullGuard(), CheckFixture.withStd(source(body)));
	}

	private function source(body: String): String {
		return 'class C { function f(a: String, e: E, ?name: String): Int { $body } }';
	}

	/** The fix of an always-true `if` over `body`, standing at the `@` of `around`, leaves `kept` in its place and nothing else changes. */
	private function assertFixed(around: String, body: String, kept: String): Void {
		final whole: String = source('if (name == null) return 0; $around return 1;');
		final src: String = whole.replace('@', 'if (name != null) $body');
		Assert.equals(whole.replace('@', kept), CheckFixture.fixedSource(new DeadNullGuard(), src));
	}

}
