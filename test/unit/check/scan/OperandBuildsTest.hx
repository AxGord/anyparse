package unit.check.scan;

import anyparse.check.common.literals.FoldStringLiterals;

/**
 * Which build the operand binder answers for. A rule that reads an operand takes the member the index keeps, one build's; a
 * lambda assigned to a member is typed only where every build reaches the same one, for such a rule too. Asked through the
 * fold of adjacent literals, which rewrites an operand once it is known to be a `String` and no `Path` overloading `+`.
 */
class OperandBuildsTest extends Test {

	/** Two superclasses with the same `label` and `each`, and with a `slot`, a `dep` and a `take` of different types. */
	private static final LIB: String = 'abstract Path(String) from String to String {
	@:op(A + B)
	static function join(a: Path, b: String): Path {
		return a;
	}
}

typedef Texts = { run: (String) -> String };
typedef Paths = { run: (Path) -> String };

class Below extends Unread {
	public var own: String;
}

class TextDep {
	public var slot: (String) -> String;
}

class PathDep {
	public var slot: (Path) -> String;
}

class OfText {
	public var label: String;
	public var slot: (String) -> String;
	public var dep: TextDep;
	public function each(f: (String) -> String): String {
		return f(label);
	}
	public function take(o: Texts): Void {}
}

class OfPath {
	public var label: String;
	public var slot: (Path) -> String;
	public var dep: PathDep;
	public function each(f: (String) -> String): String {
		return f(label);
	}
	public function take(o: Paths): Void {}
}
';

	/** A member or a parameter past a class written as `#if` twins is read as the twin the index keeps declares it. */
	@:pin('control')
	@:killer('M-BINDER-EVERY-BUILD-ALWAYS')
	@:killer('M-BINDER-NEW-EVERY-BUILD')
	public function testAnOperandPastATwinClassIsReadInTheBuildTheIndexKeeps(): Void {
		for (operand in ['label', 'this.label', 'sub.label', 'twin.label']) assertFolded(true, '$operand + "x" + "y"');
		for (call in ['each', 'this.each', 'sub.each', 'twin.each']) assertFolded(true, '$call(i -> i + "x" + "y")');
		final twin: String = 'class Twin extends OfText {\n\tfunction f(): Void {\n\t\teach(i -> i + "x" + "y");\n\t}\n}';
		Assert.equals(1, editsOf('#if js\n$twin\n#else\nclass Twin extends OfPath {}\n#end'));
	}

	/** A lambda assigned to a member another build may declare with another type is typed by nothing. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-TARGET-ONE-BUILD')
	@:killer('M-BINDER-SETTLED-ELSE-CUT')
	public function testALambdaAssignedPastATwinClassIsTypedByNothing(): Void {
		for (target in ['slot', 'this.slot', 'sub.slot', 'twin.slot', 'dep.slot', 'sub.dep.slot'])
			assertFolded(false, '$target = i -> i + "x" + "y"');
		assertFolded(false, 'final held = sub.dep; held.slot = i -> i + "x" + "y"');
		assertFolded(true, 'text.slot = i -> i + "x" + "y"');
	}

	/** A field of an object literal handed to a callee of one build is typed by nothing, where a typedef names the structure. */
	@:pin('control')
	@:killer('M-MEMBER-SOURCE-STRUCTURE-ONE-BUILD')
	public function testAFieldHandedPastATwinClassIsTypedByNothing(): Void {
		assertFolded(false, 'twin.take({ run: i -> i + "x" + "y" })');
		assertFolded(true, 'final held: Texts = { run: i -> i + "x" + "y" }');
	}

	/** A member a class declares itself is read though a supertype of the class is not: nothing inherited can stand before it. */
	@:pin('control')
	@:killer('M-BINDER-OWN-MEMBER-CUT')
	public function testAMemberDeclaredBelowAnUnreadSupertypeIsRead(): Void {
		assertFolded(true, 'below.own + "x" + "y"');
		assertFolded(false, 'below.label + "x" + "y"');
	}

	private function assertFolded(folded: Bool, statement: String): Void {
		final edits: Int = editsOf('#if js
class Twin extends OfText {}
#else
class Twin extends OfPath {}
#end

class Sub extends Twin {
	function f(sub: Sub, twin: Twin, text: TextDep, below: Below): Void {
		$statement;
	}
}');
		Assert.equals(folded ? 1 : 0, edits, statement);
	}

	/** The edits the fold makes of the one chain it reports in `source`. */
	private function editsOf(source: String): Int {
		final run: FixRun = CheckFixture.fixRun(new FoldStringLiterals(), [
			{ file: 'Sub.hx', source: 'import Lib;\n\n$source' },
			{ file: 'Lib.hx', source: LIB }
		]);
		Assert.equals(1, run.violations.length, source);
		return run.edits.length;
	}

}
