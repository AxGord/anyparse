package unit.check.common.expressions;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.common.expressions.PreferFinal;
import anyparse.check.common.expressions.SplitVarDeclaration;
import anyparse.check.common.unused.UnusedLocal;
import anyparse.query.Cli;
import unit.cli.CliFixture;

/**
 * A declaration of several names bound by an annotated initializer (`var err, _, remote = @await query(q);`) is one
 * construct to the build macro that reads the annotation: the number and the order of the names is its contract. No rule
 * may split it, report a name of it as unused, or touch it in a whole `lint --fix` run.
 */
class SplitVarAwaitDeclarationTest extends Test {

	private static final UNIT: String = 'var err, _, remote = @await query(q);';

	@:pin('control')
	@:killer('M-SPLIT-VAR-UNIT-SPLIT')
	public function testAnnotatedInitializerIsNotSplit(): Void {
		assertNotSplit(UNIT);
		assertNotSplit('var err, _, _ = @await query(q);');
		assertNotSplit('final err, remote = @await query(q);');
	}

	/** Any annotation counts: which one a build macro reads is the macro's own choice. */
	@:pin('control')
	@:killer('M-SPLIT-VAR-UNIT-SPLIT')
	public function testAnyAnnotationNameIsNotSplit(): Void {
		assertNotSplit('var err, remote = @:wait query(q);');
		assertNotSplit('var err, remote = @fork(2) query(q);');
	}

	/** The names bound are those up to the annotated initializer, which need not be the last one. */
	@:pin('control')
	@:killer('M-NAMES-UNIT-LAST-ONLY')
	public function testAnnotatedInitializerBeforeTheLastIsNotSplit(): Void {
		assertNotSplit('var err, remote = @await query(q), tail = 3;');
		assertNotSplit('var first = @await query(q), tail = 3;');
	}

	@:pin('control')
	@:killer('M-NAMES-UNIT-ALWAYS')
	public function testPlainInitializerStillSplits(): Void {
		Assert.equals(1, CheckFixture.violations(new SplitVarDeclaration(), wrap('var x, y = 2;')).length);
	}

	/** An annotation inside an initializer yields one value there, so it binds no other name. */
	@:pin('control')
	@:killer('M-NAMES-UNIT-ANY-DEPTH')
	public function testAnnotationInsideAnInitializerStillSplits(): Void {
		Assert.equals(1, CheckFixture.violations(new SplitVarDeclaration(), wrap('var x = 1, y = f(@await query(q));')).length);
	}

	@:pin('control')
	@:killer('M-UNUSED-LOCAL-UNIT-REPORTED')
	public function testUnusedNamesOfTheUnitAreNotReported(): Void {
		Assert.same([], unusedNames(UNIT));
	}

	/** `tail` stands after the annotated initializer and is still a name of the same declaration. */
	@:pin('control')
	@:killer('M-UNUSED-LOCAL-UNIT-TAIL-REPORTED')
	public function testUnusedNameAfterTheAnnotatedInitializerIsNotReported(): Void {
		Assert.same([], unusedNames('var err, remote = @await query(q), tail = 3;'));
	}

	@:pin('control')
	@:killer('M-NAMES-UNIT-ALWAYS')
	public function testUnusedNamesOutsideAUnitAreReported(): Void {
		Assert.equals(2, unusedNames('var x, y = 2;').length);
		Assert.equals(1, unusedNames('var x = @await query(q);').length);
	}

	/** A declaration nested in the annotated value is not a name of the unit. */
	@:pin('control')
	@:killer('M-UNUSED-LOCAL-UNIT-SWALLOWS-VALUE')
	public function testUnusedLocalInsideTheValueIsReported(): Void {
		Assert.equals(1, unusedNames('var err, remote = @await query(function() { var inner = 1; });').length);
	}

	@:pin('guard')
	public function testPreferFinalLeavesTheUnit(): Void {
		Assert.equals(0, CheckFixture.violations(new PreferFinal(), wrap(UNIT)).length);
	}

	/** Every rule a default run enables, to the fixed point: the declaration comes out as written. */
	@:pin('control')
	@:killer('M-SPLIT-VAR-UNIT-SPLIT')
	public function testLintFixKeepsTheDeclaration(): Void {
		#if (sys || nodejs)
		final src: String = 'package p;\n\nclass C {\n\tpublic function f(q:String):Void {\n\t\t$UNIT\n\t\tuse(err);\n\t}\n}\n';
		final dir: String = CliFixture.writeDir('fixsplitvarawait', [{ name: 'Foo.hx', source: src }]);
		final path: String = '$dir/Foo.hx';
		Assert.equals(0, Cli.run(['lint', '--fix', '--no-oracle', path]));
		final out: String = File.getContent(path);
		CliFixture.removeDir(dir);
		Assert.isTrue(out.indexOf(UNIT) != -1, 'the declaration is kept: $out');
		#else
		Assert.pass('non-sys target');
		#end
	}

	private function assertNotSplit(declaration: String): Void {
		Assert.equals(0, CheckFixture.violations(new SplitVarDeclaration(), wrap(declaration)).length, declaration);
		Assert.equals(wrap(declaration), CheckFixture.fixedSource(new SplitVarDeclaration(), wrap(declaration)));
	}

	private function unusedNames(declaration: String): Array<String> {
		return CheckFixture.violations(new UnusedLocal(), wrap(declaration)).map(v -> v.message);
	}

	private function wrap(body: String): String {
		return 'class C {\n\tfunction f() {\n\t\t$body\n\t}\n}';
	}

}
