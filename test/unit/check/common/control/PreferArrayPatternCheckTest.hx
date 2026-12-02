package unit.check.common.control;

import anyparse.check.Check;
import anyparse.check.Linter;
import anyparse.check.common.control.PreferArrayPattern;
import anyparse.query.CanonicalEdit;

/**
 * The `prefer-array-pattern` check: a whole value that opens with an exact-length test of an array and reads its
 * elements by constant index at least twice is flagged, and the fix rewrites it as a switch over the array with a
 * list pattern naming the elements. Each leave-alone row is the neighbouring shape the fold must not touch.
 */
class PreferArrayPatternCheckTest extends Test {

	@:pin('control')
	@:killer('M-APAT-NO-REWRITE')
	public function testFoldsAOneElementTestIntoAListPattern(): Void {
		final src: String = fixture("return p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2;");
		Assert.equals(1, violations(src).length);
		final edits: Array<FixEdit> = fixEdits(src);
		Assert.equals(1, edits.length);
		Assert.equals("switch p.kids {\n\tcase [only]:\n\t\tonly.name == 'x' && only.size == 2;\n\tcase _: false;\n}", edits[0].text);
		Assert.isTrue(applyFixOnce(src).indexOf('case [only]:') != -1);
	}

	@:pin('control')
	@:killer('M-APAT-NO-REWRITE')
	public function testFoldsATwoElementTestInAnExpressionBody(): Void {
		final src: String = 'class C {\n\tfinal kids: Array<C> = [];\n\tfinal size: Int = 0;\n\n'
			+ '\tfunction f(): Bool\n\t\treturn kids.length == 2 && kids[0].size == 1 && kids[1].size == 2;\n}\n';
		final edits: Array<FixEdit> = fixEdits(src);
		Assert.equals(1, edits.length);
		Assert.equals(
			'switch kids {\n\tcase [first, second]:\n\t\tfirst.size == 1 && second.size == 2;\n\tcase _: false;\n}', edits[0].text
		);
	}

	public function testFoldsADeclarationInitializer(): Void {
		final src: String = fixture("final ok: Bool = p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2;\n\t\treturn ok;");
		Assert.equals(1, fixEdits(src).length);
	}

	@:pin('control')
	@:killer('M-APAT-ASSIGN-SLOT')
	public function testFoldsAnAssignedValue(): Void {
		final src: String = fixture(
			"var ok: Bool = false;\n\t\tok = p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2;\n\t\treturn ok;"
		);
		final edits: Array<FixEdit> = fixEdits(src);
		Assert.equals(1, edits.length);
		Assert.equals("switch p.kids {\n\tcase [only]:\n\t\tonly.name == 'x' && only.size == 2;\n\tcase _: false;\n}", edits[0].text);
	}

	@:pin('control')
	@:killer('M-APAT-LAMBDA-SLOT')
	public function testFoldsALambdaBody(): Void {
		final src: String = fixture(
			"final test: C -> Bool = q -> q.kids.length == 1 && q.kids[0].name == 'x' && q.kids[0].size == 2;\n\t\treturn test(p);"
		);
		final edits: Array<FixEdit> = fixEdits(src);
		Assert.equals(1, edits.length);
		Assert.equals("switch q.kids {\n\tcase [only]:\n\t\tonly.name == 'x' && only.size == 2;\n\tcase _: false;\n}", edits[0].text);
	}

	@:pin('control')
	@:killer('M-APAT-ANY-SLOT')
	public function testAConjunctionUnderAnOrIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2 || q();")).length);
	}

	@:pin('control')
	@:killer('M-APAT-SHADOWED-ROOT')
	public function testARestThatRebindsTheListRootIsLeftAlone(): Void {
		final src: String = fixture('return p.kids.length == 1 && p.kids[0].size == 2 && p.kids[0].kids.exists(p -> p.kids[0] == null);');
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-APAT-SINGLE-READ')
	public function testASingleElementReadIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.kids.length == 1 && p.kids[0].name == 'x';")).length);
	}

	@:pin('guard')
	public function testATestInTheMiddleOfAChainIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return q() && p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2;")).length);
	}

	@:pin('control')
	@:killer('M-APAT-ANY-SLOT')
	public function testAnIfConditionIsLeftAlone(): Void {
		final src: String = fixture("if (p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2) trace(1);\n\t\treturn true;");
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-APAT-IMPURE-SUBJECT')
	public function testACallSubjectIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.list().length == 1 && p.list()[0].name == 'x' && p.list()[0].size == 2;")).length);
	}

	@:pin('control')
	@:killer('M-APAT-READ-OUTSIDE')
	public function testAnElementReadOutsideTheConjunctionIsLeftAlone(): Void {
		final src: String = fixture(
			"final ok: Bool = p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == 2;\n\t\treturn ok || p.kids[0].size > 0;"
		);
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-APAT-OTHER-INDEX')
	public function testAnIndexPastTheLengthIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[1].size == 2;")).length);
	}

	@:pin('control')
	@:killer('M-APAT-WRITE-IN-REST')
	public function testAWriteInTheRestIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.kids.length == 1 && p.kids[0].size++ > 0 && p.kids[0].name == 'x';")).length);
	}

	@:pin('control')
	@:killer('M-APAT-NOT-ARRAY')
	public function testAListThatIsNoArrayIsLeftAlone(): Void {
		Assert.equals(0, violations(fixture("return p.vec.length == 1 && p.vec[0].name == 'x' && p.vec[0].size == 2;")).length);
	}

	@:pin('control')
	@:killer('M-APAT-COMMENT')
	public function testACommentInTheTestIsLeftAlone(): Void {
		final src: String = fixture("return p.kids.length == 1 /* one */ && p.kids[0].name == 'x' && p.kids[0].size == 2;");
		Assert.equals(0, violations(src).length);
	}

	@:pin('control')
	@:killer('M-APAT-TAKEN-NAME')
	public function testATakenNameIsNumbered(): Void {
		final src: String = fixture(
			"final only: Int = 1;\n\t\treturn p.kids.length == 1 && p.kids[0].name == 'x' && p.kids[0].size == only;"
		);
		final edits: Array<FixEdit> = fixEdits(src);
		Assert.equals(1, edits.length);
		Assert.equals("switch p.kids {\n\tcase [only2]:\n\t\tonly2.name == 'x' && only2.size == only;\n\tcase _: false;\n}", edits[0].text);
	}

	public function testRegisteredAsAVerifiedFix(): Void {
		CheckFixture.assertRegistered('prefer-array-pattern');
		Assert.isTrue(Linter.byId('prefer-array-pattern') is RiskyFix, 'the switch is oracle-verified, never applied unverified');
	}

	/** `body` as the body of a method of a class holding an array, a vector and a method returning an array. */
	private function fixture(body: String): String {
		return 'class C {\n\tfinal kids: Array<C> = [];\n\tfinal vec: haxe.ds.Vector<C> = new haxe.ds.Vector(1);\n'
			+ "\tfinal name: String = '';\n\tvar size: Int = 0;\n\n\tfunction list(): Array<C>\n\t\treturn kids;\n\n"
			+ '\tfunction q(): Bool\n\t\treturn true;\n\n\tfunction f(p: C): Bool {\n\t\t$body\n\t}\n}\n';
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(new PreferArrayPattern(), src);
	}

	private function fixEdits(src: String): Array<FixEdit> {
		return CheckFixture.edits(new PreferArrayPattern(), src);
	}

	/** Run `fix` and re-emit through the canonical writer, `reformat` on so the fixture need not be canonical. */
	private function applyFixOnce(src: String): String {
		return switch CanonicalEdit.canonicalize(src, fixEdits(src), true, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): throw message;
		};
	}

}
