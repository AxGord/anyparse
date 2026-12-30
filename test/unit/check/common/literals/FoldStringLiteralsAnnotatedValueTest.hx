package unit.check.common.literals;

/**
 * An annotated value (`@await f()`) is what a build macro looks for in the code, and it does not look inside a string
 * literal: moved into `'${ … }'`, the value stays unread and the class stops compiling. So `fold-adjacent-string-literals`
 * keeps such an operand out of a literal and still folds the operands before it.
 */
class FoldStringLiteralsAnnotatedValueTest extends FoldStringLiteralsCheckTestBase {

	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-VALUE-MERGED')
	public function testAnnotatedOperandIsNotMerged(): Void {
		Assert.equals(0, violations(wrap("'id ' + @await getId()")).length);
		Assert.equals(0, violations(wrap("'id ' + Std.string(@await getId())")).length);
		Assert.equals(0, violations(wrap("'id ' + f(@await getId())")).length);
		Assert.equals(0, violations(wrap("(@await getId()) + ' is the id'")).length);
	}

	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-VALUE-MERGED')
	public function testAnnotatedOperandBeforeTheFirstLiteralIsNotMerged(): Void {
		Assert.equals(0, violations(wrap("a + (@await getId()) + ' is the id'")).length);
	}

	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-VALUE-MERGED')
	public function testOperandsBeforeAnAnnotatedOneStillFold(): Void {
		Assert.equals("'id of $name: '", foldOf(wrap("'id of ' + name + ': ' + @await getId()")));
	}

	/** The value is in the literal already, so joining the literal with its neighbour moves nothing into one. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LITERAL-REFUSED')
	public function testLiteralHoldingAnAnnotatedValueStillFolds(): Void {
		Assert.equals("'id ${@await getId()} end'", foldOf(wrap("'id ${@await getId()}' + ' end'")));
	}

	/** A run of operands inside a conditional-compilation branch is folded by its own decomposition, which keeps the value out too. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-VALUE-MERGED')
	public function testAnnotatedOperandInAConditionalRunIsNotMerged(): Void {
		final run: String =
			"class C { function f(p: String) { final a = 'head\\n' + #if flash 'b: ' + g(@await p) + '\\n' + #end 'tail\\n'; } }";
		Assert.equals(0, violations(run).length);
		Assert.equals("'b: ${g(p)}\\n'", foldOf(run.replace('@await ', '')));
	}

	/**
	 * Without parentheses the parser hangs the rest of the chain on the annotation, while the compiler binds it to the operand
	 * it stands in front of. That operand stays out of a literal wherever the inner chain ends.
	 */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LEFT-EDGE-MERGED')
	public function testOperandAnAnnotationBindsToIsNotMergedWithWhatFollows(): Void {
		for (expr in [
			"'id ' + @await f() + ' end'",
			"@await f() + 'a' + 'b'",
			"@await f() + 'a' == s",
			"@await f().g + name + ' end'",
			"@await @:keep f() + 'a'"
		]) {
			Assert.equals(0, violations(wrap(expr)).length, expr);
			Assert.equals('', foldOf(wrap(expr)), expr);
		}
	}

	/** The operands before the annotation fold as a chain of their own, and nothing after it moves. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LEFT-EDGE-MERGED')
	public function testOnlyTheOperandsBeforeTheAnnotationFold(): Void {
		assertFolds("'a' + name + 'b' + @await f() + 'c'", "'a${name}b' + @await f() + 'c'");
		assertFolds("'id ' + name + @await f() + name + ' end'", "'id $name' + @await f() + name + ' end'");
	}

	/** Only the operand the annotation binds to is held back: an argument of the annotated call folds as anywhere else. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LEFT-EDGE-EVERYWHERE')
	public function testArgumentOfAnAnnotatedCallStillFolds(): Void {
		assertFolds("@await f('a' + b)", "@await f('a$b')");
		assertFolds("@await f('a' + b) + ' end'", "@await f('a$b') + ' end'");
	}

	/** An annotated literal may take what follows it: its own text is in the literal already. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LITERAL-REFUSED')
	public function testAnnotatedLiteralStillFolds(): Void {
		assertFolds("@:keep 'a' + b", "@:keep 'a$b'");
	}

	/** The annotation before a conditional-compilation region binds to the first operand of whichever branch is compiled. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-REGION-BRANCH-MERGED')
	public function testOperandAnAnnotationBindsToInARegionBranchIsNotMerged(): Void {
		for (expr in [
			"@await #if flash f() + 'x' #else g() #end",
			"@await #if flash f() #else g() + 'y' #end + ' end'"
		]) Assert.equals(0, violations(wrap(expr)).length, expr);
	}

	/** Inside brackets the annotation binds to the brackets, not to the operand they open with. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LEFT-EDGE-EVERYWHERE')
	public function testOperandInsideAnnotatedBracketsStillFolds(): Void {
		assertFolds("@await [b + 'a']", "@await ['${b}a']");
		assertFolds("@await (b + 'a')", "@await ('${b}a')");
	}

	/** What stands after the annotated region is not annotated. */
	@:pin('control')
	@:killer('M-FOLD-ANNOTATED-LEFT-EDGE-EVERYWHERE')
	public function testChainAfterAnAnnotatedRegionStillFolds(): Void {
		assertFolds("@await #if flash f() #else g() #end == b + 'a'", "@await #if flash f() #else g() #end == '${b}a'");
	}

	private function assertFolds(from: String, to: String, ?pos: haxe.PosInfos): Void {
		Assert.equals(wrap(to), CheckFixture.fixedSource(new FoldStringLiterals(), wrap(from)), pos);
	}

}
