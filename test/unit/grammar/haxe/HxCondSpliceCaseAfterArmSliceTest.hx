package unit.grammar.haxe;

import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import anyparse.grammar.haxe.stmt.HxStatement;
import anyparse.grammar.haxe.stmt.HxSwitchCase;
import utest.Assert;

/**
 * A `#if` region that spells the LABEL of a switch arm once per branch is an arm of the switch wherever it stands: after
 * another arm, whose body ends before it, as well as first. Its shared body is laid out as a plain arm's body is.
 */
@:nullSafety(Strict) class HxCondSpliceCaseAfterArmSliceTest extends HxTestHelpers {

	/** The label of the arm, spelled once per branch, each marker on its own line of a switch in a method. */
	private static final LABEL: String = "#if foo\n\t\t\tcase 'a', 'b':\n\t\t\t#else\n\t\t\tcase 'a':\n\t\t\t#end";

	/** The expression reading of a raw region needs an expression after it, so a `var` leaves the statement reading alone. */
	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-LABEL')
	public function testTheRegionAfterAnArmIsTheNextArm(): Void {
		assertArms('case \'p\': g(); h(); $LABEL var i = 1; k(i); case _:', [2, -2, 0]);
	}

	@:pin('control')
	@:killer('M-SPLICE-EXPR-TAKES-A-LABEL')
	public function testARegionBeforeAnExpressionIsTheNextArm(): Void {
		assertArms('case \'p\': g(); h(); $LABEL i(); case _:', [2, -1, 0]);
	}

	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-DEFAULT')
	public function testARegionLedByDefaultIsTheNextArm(): Void {
		assertArms("case 'p': g(); #if foo default: #else case _: #end var i = 1; k(i);", [1, -2]);
	}

	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-LABEL')
	public function testAnEmptyArmBeforeTheRegionStaysEmpty(): Void {
		assertArms('case \'p\': $LABEL var i = 1; k(i); case _:', [0, -2, 0]);
	}

	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-LABEL')
	public function testTheRegionMayBeTheLastArm(): Void {
		assertArms('case \'p\': g(); $LABEL var i = 1;', [1, -1]);
	}

	/** The token that leads the region stands past a comment on the condition's line. */
	@:pin('control')
	@:killer('M-COND-LED-COMMENT-BLIND')
	public function testACommentAfterTheConditionHidesNoLabel(): Void {
		assertArms("case 'p': g(); #if foo // why\n case 'a', 'b': #else case 'a': #end var i = 1;", [1, -1]);
	}

	/** A region of whole clauses has no shared body, so it stays structured after an arm and before a label region alike. */
	@:pin('control')
	@:killer('M-SPLICE-CASE-MAY-BE-EMPTY')
	public function testARegionOfWholeClausesStaysStructured(): Void {
		final cases: Array<HxSwitchCase> = casesOf('case \'p\': g(); #if foo case \'a\': h(); #end $LABEL i(); case _:');
		Assert.equals(4, cases.length);
		Assert.isTrue(cases[1].match(Conditional(_)));
		Assert.isTrue(cases[2].match(CondSpliceCase(_)));
	}

	/** Only the token that leads the region decides: the nested switch's labels do not make the dangling `else` an arm. */
	@:pin('control')
	@:killer('M-COND-LED-ANY-TOKEN')
	public function testADanglingElseHoldingASwitchStaysAStatement(): Void {
		final body: Array<HxStatement> =
			armBody(casesOf("case 'p': g(); #if foo if (x) switch b { case 1: q(); } else #end m(); case _:")[0]);
		Assert.equals(2, body.length);
		Assert.isTrue(body[1].match(CondSpliceStmt(_)));
	}

	/** The marker of that splice stands at the indent of the statement it leads, whatever lines its fragment holds. */
	@:pin('control')
	@:killer('M-COND-LED-ANY-TOKEN', 'M-SPLICE-MARKER-ANY-LABEL')
	public function testADanglingElseHoldingASwitchKeepsItsMarker(): Void {
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t\t#if foo\n\t\t\t\tif (x) switch b {\n\t\t\t\t\tcase 1: q();\n"
			+ '\t\t\t\t} else\n\t\t\t\t#end\n\t\t\t\tm();\n'
		);
	}

	/** `pony/Tools.hx`: a guard in the label, one statement in the body, arms after it. */
	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-FLAT')
	public function testAGuardedLabelRoundTrips(): Void {
		assertRoundTrips(
			'\t\t\tcase TEnum(t):\n\t\t\t\tcreate(t);\n\t\t\t#if (haxe_ver >= 4.100)\n\t\t\tcase TObject if (!Std.isOfType(obj, Class)):\n'
			+ '\t\t\t#else\n\t\t\tcase TObject if (!Std.is(obj, Class)):\n\t\t\t#end\n\t\t\t\t_clone(obj);\n'
			+ '\t\t\tcase TClass(String):\n\t\t\t\tobj;\n'
		);
	}

	/** `pony/magic/builder/ExtendedPropertiesBuilder.hx`: a body of several statements, an `if` among them. */
	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-FLAT')
	public function testABodyOfSeveralStatementsRoundTrips(): Void {
		assertRoundTrips(
			'\t\t\tcase EVars(args):\n\t\t\t\tused[lvl] = a;\n\t\t\t#if (haxe_ver >= 4)\n\t\t\tcase EFunction(FNamed(name), f):\n'
			+ '\t\t\t#else\n\t\t\tcase EFunction(name, f):\n\t\t\t#end\n\t\t\t\tfinal a:Array<String> = lvlused();\n'
			+ '\t\t\t\tif (name != null)\n\t\t\t\t\ta.push(name);\n\t\t\t\tused[lvl] = a;\n\t\t\tcase _:\n'
		);
	}

	/** A first statement written on the `#end` line stays there. */
	@:pin('control')
	@:killer('M-NEST-PAD-TWICE')
	public function testAStatementOnTheMarkerLineStaysThere(): Void {
		assertRoundTrips('\t\t\t$LABEL g();\n\t\t\t\th();\n\t\t\t$LABEL i();\n');
	}

	/** A statement that is not the last yields no value, so its `if` body takes the statement policy. */
	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-ALL-VALUES')
	public function testAnIfBeforeTheLastStatementIsLaidOutAsInAPlainArm(): Void {
		assertLaidOutAsAPlainArm('if (c)\n\t\t\t\t\tthrow x;\n\t\t\t\tg();');
	}

	/** A nested switch that ends the body reads the policy of a switch in value position. */
	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-NO-VALUE')
	public function testASwitchEndingTheBodyIsLaidOutAsInAPlainArm(): Void {
		assertLaidOutAsAPlainArm('g();\n\t\t\t\tswitch b {\n\t\t\t\t\tcase 1: h();\n\t\t\t\t}');
	}

	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-LOOSE-SEMI')
	public function testAStraySemicolonIsLaidOutAsInAPlainArm(): Void {
		assertLaidOutAsAPlainArm('{\n\t\t\t\t\tg();\n\t\t\t\t};\n\t\t\t\th();');
	}

	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-FLAT')
	public function testCommentsAreLaidOutAsInAPlainArm(): Void {
		assertLaidOutAsAPlainArm('// lead\n\t\t\t\tg(); // trail\n\t\t\t\t// own\n\n\t\t\t\th();');
	}

	/** A nested region's opening directive and condition are no token of the fragment, so the label behind them leads it. */
	@:pin('control')
	@:killer('M-COND-LED-NESTED-BLIND')
	public function testALabelBehindANestedRegionLeadsTheRegion(): Void {
		assertArms(
			"case 'p': g(); #if foo #if bar case 'a', 'b': #else case 'b': #end #else case 'a': #end var i = 1; k(i); case _:", [1, -2, 0]
		);
	}

	@:pin('control')
	@:killer('M-COND-LED-ELSE-BLIND')
	public function testALabelBehindAnEmptyBranchLeadsTheRegion(): Void {
		assertArms("case 'p': g(); #if foo #else case 'a': #end var i = 1; k(i); case _:", [1, -2, 0]);
	}

	@:pin('control')
	@:killer('M-COND-LED-ELSEIF-BARE', 'M-COND-LED-FIRST-WORD-ONLY')
	public function testALabelBehindAnEmptyBranchAndAConditionLeadsTheRegion(): Void {
		assertArms("case 'p': g(); #if foo #elseif bar case 'a': #end var i = 1; k(i); case _:", [1, -2, 0]);
	}

	@:pin('control')
	@:killer('M-SPLICE-CASE-BODY-FLAT')
	public function testALabelBehindBranchDirectivesRoundTrips(): Void {
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t#if foo\n\t\t\t#if bar\n\t\t\tcase 'a', 'b':\n\t\t\t#else\n\t\t\tcase 'b':\n\t\t\t#end\n"
			+ "\t\t\t#else\n\t\t\tcase 'a':\n\t\t\t#end\n\t\t\t\th();\n\t\t\t\ti();\n\t\t\tcase _:\n"
		);
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t#if foo\n\t\t\t#else\n\t\t\tcase 'a':\n\t\t\t#end\n\t\t\t\th();\n\t\t\t\ti();\n"
			+ '\t\t\tcase _:\n'
		);
	}

	/** The directives are stepped over, the fragment is not searched: a dangling `else` behind a nested `#if` is a statement. */
	@:pin('control')
	@:killer('M-COND-LED-ANY-TOKEN')
	public function testADanglingElseUnderANestedRegionStaysAStatement(): Void {
		final body: Array<HxStatement> = armBody(
			casesOf("case 'p': g(); #if foo #if bar if (x) switch b { case 1: q(); } else #end #end m(); case _:")[0]
		);
		Assert.equals(2, body.length);
		Assert.isTrue(body[1].match(CondSpliceStmt(_)));
	}

	@:pin('control')
	@:killer('M-SPLICE-CASE-MAY-BE-EMPTY')
	public function testWholeClausesUnderANestedRegionStayStructured(): Void {
		final cases: Array<HxSwitchCase> = casesOf('case \'p\': g(); #if foo #if bar case \'a\': h(); #end #end $LABEL i(); case _:');
		Assert.equals(4, cases.length);
		Assert.isTrue(cases[1].match(Conditional(_)));
	}

	/** A region led by a statement stays in the arm before it, and its `#if` stands where its label and other markers do. */
	@:pin('control')
	@:killer('M-SPLICE-MARKER-IGNORES-LABEL')
	public function testARegionThatGoesOnToALabelKeepsItsMarkerAtTheLabels(): Void {
		assertArms("case 'p': g(); #if foo k(); case 'a', 'b': #end var i = 1; case _:", [2, 0]);
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t#if foo\n\t\t\t\tk();\n\t\t\tcase 'a', 'b':\n\t\t\t#end\n\t\t\t\th();\n\t\t\tcase _:\n"
		);
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t#if foo\n\t\t\t\tk();\n\t\t\t#else\n\t\t\tcase 'a':\n\t\t\t#end\n\t\t\t\th();\n"
			+ '\t\t\tcase _:\n'
		);
	}

	/** A comment before the region belongs to the arm the region opens, so it stands at the labels even when written deeper. */
	@:pin('control')
	@:killer('M-SPLICE-STMT-TAKES-A-LABEL')
	public function testACommentBeforeTheRegionStandsAtTheLabels(): Void {
		final rest: String = '$LABEL\n\t\t\t\th();\n\t\t\tcase _:\n';
		assertWritten(
			'\t\t\tcase \'p\':\n\t\t\t\tg();\n\t\t\t// lead\n\t\t\t$rest', '\t\t\tcase \'p\':\n\t\t\t\tg();\n\t\t\t\t// lead\n\t\t\t$rest'
		);
		assertRoundTrips('\t\t\tcase \'p\':\n\t\t\t\tg();\n\t\t\t// lead\n\t\t\t$rest');
	}

	/** A conditional policy places the region's markers and nothing else: the shared body stays one level below the labels. */
	@:pin('control')
	@:killer('M-KEYWORD-MARKER-MOVES-BODY', 'M-KEYWORD-MARKER-NO-POLICY')
	public function testAMarkerPolicyMovesNoBody(): Void {
		for (policy => margin in ['alignedDecrease' => '\t\t', 'fixedZero' => '']) {
			final region: String =
				'$margin#if foo\n\t\t\tcase \'a\', \'b\':\n$margin#else\n\t\t\tcase \'a\':\n$margin#end\n\t\t\t\th();\n\t\t\t\ti();\n';
			assertRoundTrips('$region\t\t\tcase \'p\':\n\t\t\t\tg();\n$region\t\t\t// lead\n\t\t\tcase _:\n\t\t\t\tj();\n', policy);
		}
	}

	/** A region of metadata named by a label's word holds no label, so its `#if` stands with the statement it leads. */
	@:pin('control')
	@:killer('M-FRAGMENT-NO-META')
	public function testARegionOfMetadataKeepsItsMarker(): Void {
		assertRoundTrips(
			"\t\t\tcase 'p':\n\t\t\t\tg();\n\t\t\t\t#if foo\n\t\t\t\t@:default\n\t\t\t\t#end\n\t\t\t\th();\n\t\t\t\ti();\n\t\t\tcase _:\n"
		);
	}

	/** The arms of the switch hold `lengths` statements each, a negative number for an arm whose label is a region. */
	private function assertArms(arms: String, lengths: Array<Int>): Void {
		Assert.same(lengths, casesOf(arms).map(armLength), arms);
	}

	private function armLength(arm: HxSwitchCase): Int {
		return switch arm {
			case CondSpliceCase(inner): -inner.body.length;
			case null, _: armBody(arm).length;
		};
	}

	private function armBody(arm: HxSwitchCase): Array<HxStatement> {
		return switch arm {
			case CaseBranch(branch): branch.body;
			case null, _: throw 'expected CaseBranch';
		};
	}

	private function casesOf(arms: String): Array<HxSwitchCase> {
		final body: Array<HxStatement> = fnBodyStmts(parseSingleFnDecl('class C { function f(): Void { switch (x) { $arms } } }'));
		return switch body[0] {
			case SwitchStmt(stmt): stmt.cases;
			case null, _: throw 'expected SwitchStmt';
		};
	}

	/** `body`, as a plain arm lays it out below its label, stands the same below a label region, first or after an arm. */
	private function assertLaidOutAsAPlainArm(body: String): Void {
		assertRoundTrips('\t\t\t$LABEL\n\t\t\t\t$body\n\t\t\tcase 1:\n\t\t\t\t$body\n\t\t\t$LABEL\n\t\t\t\t$body\n\t\t\tcase _:\n');
	}

	private function assertRoundTrips(arms: String, policy: String = 'aligned'): Void {
		assertWritten(arms, arms, policy);
	}

	private function assertWritten(expected: String, arms: String, policy: String = 'aligned'): Void {
		final json: String =
			'{"sameLine": {"caseBody": "next", "expressionCase": "same"}, "indentation": {"conditionalPolicy": "$policy"}}';
		Assert.equals(inSwitch(expected), HxWriteFixture.triviaWrite(inSwitch(arms), HaxeFormatConfigLoader.loadHxFormatJson(json)));
	}

	private function inSwitch(arms: String): String {
		return 'class C {\n\tfunction f() {\n\t\tswitch (x) {\n$arms\t\t}\n\t}\n}';
	}

}
