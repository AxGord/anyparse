package unit.check;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.FixVerifier;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.Cli;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * Edits in two files that compile only together, through `apq lint --fix` against the real compiler: a return type in
 * `A` and the local in `B` that receives it, both made `ReadOnlyArray` by `prefer-read-only-array`.
 */
@:nullSafety(Strict)
final class FixVerifierCoupledFilesE2ETest extends Test {

	#if (sys || nodejs)
	private static final A_SOURCE: String = 'class A {\n\tpublic function new() {}\n\n\tpublic function checked():Array<Int>\n'
		+ '\t\treturn _c;\n\n\tfinal _c:Array<Int> = [];\n}\n';
	private static final B_SOURCE: String =
		'class B {\n\tpublic static function f(a:A) {\n\t\tfinal xs:Array<Int> = a.checked();\n\t\tfor (x in xs) trace(x);\n\t}\n}\n';

	/** `A` with a parameter `B` hands its local to: each file's edits alone break the other, together they build. */
	private static final A_MUTUAL: String = 'class A {\n\tpublic function new() {}\n\n\tpublic function checked():Array<Int>\n'
		+ '\t\treturn _c;\n\n\tpublic function take(ys:Array<Int>):Int\n\t\treturn ys.length;\n\n'
		+ '\tfinal _c:Array<Int> = [];\n}\n';

	private static final B_MUTUAL: String =
		'class B {\n\tpublic static function f(a:A) {\n\t\tfinal xs:Array<Int> = a.checked();\n\t\ttrace(a.take(xs));\n\t}\n}\n';

	/** A return type whose caller hands it to a library `Array` parameter: its retype breaks `Main`, a file nobody edits. */
	private static final C_SOURCE: String = 'class C {\n\tpublic function new() {}\n\n\tpublic function items():Array<Int>\n'
		+ '\t\treturn _i;\n\n\tfinal _i:Array<Int> = [1];\n}\n';

	private static final MAIN_SOURCE: String =
		'class Main {\n\tstatic function main() {\n\t\tB.f(new A());\n\t\ttrace([0].concat(new C().items()));\n\t}\n}\n';
	private static final CONFIG: String =
		'{"compilerOracle":[{"hxml":"check.hxml"}],"resolutionRoots":["."],"rules":{"prefer-read-only-array":{"closedWorld":true}}}';
	private static final HXML: String = '-cp .\n-main Main\n';
	#end

	/**
	 * Two files whose edits each break the other alone land together although a rejected sibling splits the batch, in one
	 * round of their own; a second run on the same tree compiles nothing for the sibling the compiler rejected.
	 */
	@:pin('control')
	@:killer('M-FIXCOUPLED-NEVER-REJUDGED')
	public function testAMutuallyCoupledPairLandsBesideARejectedSibling(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = tree(A_MUTUAL, B_MUTUAL);
		if (dir == null) return;
		final first: String = fix(dir, ['A.hx', 'B.hx', 'C.hx', 'Main.hx']);
		final a: String = File.getContent('$dir/A.hx');
		final b: String = File.getContent('$dir/B.hx');
		Assert.isTrue(a.indexOf('checked():ReadOnlyArray<Int>') >= 0, '$first\n$a');
		Assert.isTrue(a.indexOf('take(ys:ReadOnlyArray<Int>)') >= 0, a);
		Assert.isTrue(b.indexOf('final xs:ReadOnlyArray<Int> = a.checked();') >= 0, b);
		Assert.equals(C_SOURCE, File.getContent('$dir/C.hx'), 'the retype that breaks Main is reverted');
		final second: String = fix(dir, ['A.hx', 'B.hx', 'C.hx', 'Main.hx']);
		Assert.equals(-1, second.indexOf('oracle round(s)'), 'the recorded rejection is not compiled again: $second');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The return type and the local receiving it, alone in the run, are one batch accepted in one round. */
	public function testTheReturnTypeAndItsReceivingLocalLandInOneRound(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = tree(A_SOURCE, B_SOURCE);
		if (dir == null) return;
		final log: String = fix(dir, ['A.hx', 'B.hx', 'Main.hx']);
		Assert.isTrue(log.indexOf(' 1 oracle round(s)') >= 0, log);
		Assert.isTrue(File.getContent('$dir/A.hx').indexOf('checked():ReadOnlyArray<Int>') >= 0, log);
		Assert.isTrue(File.getContent('$dir/B.hx').indexOf('final xs:ReadOnlyArray<Int> = a.checked();') >= 0, log);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Two rejected files naming the same third: once the first is judged with it and the set fails, the second is not
	 * compiled alone again, since what it named was already tried and nothing it depends on has been kept since.
	 */
	@:pin('control')
	@:killer('M-FIXCOUPLED-RETRIES-TRIED-NAME')
	@:killer('M-ROUND-SOURCE-COUPLED-AS-BATCH')
	public function testASecondFileNamingAnAlreadyTriedFileIsNotJudgedAgain(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('fixverifcoupled', [
			{ name: 'A.hx', source: 'class A {\n\n\tpublic static var v = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{
				name: 'B.hx',
				source: 'class B {\n\n\tpublic static var w:Int = 1;\n\n\tpublic static function f() {\n\t\tfinal n:Int = A.v;\n'
				+ '\t\tfinal m:Int = C.u;\n\t\ttrace(n + m + w);\n\t}\n\n}\n'
			},
			{ name: 'C.hx', source: 'class C {\n\n\tpublic static var u = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{ name: 'Main.hx', source: 'class Main {\n\n\tstatic function main() {\n\t\tA.f();\n\t\tB.f();\n\t\tC.f();\n\t}\n\n}\n' },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: '{}' }
		]);
		if (!CompilerOracle.typecheck('check.hxml', dir).match(Confirmed)) {
			CliFixture.removeDir(dir);
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final files: Array<FileText> = [
			for (name in ['A', 'B', 'C']) { file: '$dir/$name.hx', source: File.getContent('$dir/$name.hx') }
		];
		final result: FixVerifyResult = FixVerifier.verify(
			files, [new TestRiskyLiteralRewrite('"x"')],
			new HaxeQueryPlugin(), [{ hxml: 'check.hxml', dir: dir, defines: [] }], File.saveContent
		);
		Assert.equals(3, result.reverted.length);
		Assert.equals(
			'[3,2,1,1,1,2]', Std.string(result.rounds.map(round -> round.files)),
			'the batch, its halves, each file alone, then A with B once'
		);
		Assert.equals(
			'[batch,cleared,halving,halving,alone,coupled]', Std.string(result.rounds.map(round -> round.source)),
			'each round is tagged with why it was spent, the pair judged together last'
		);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** The fixture tree, or null — with the scenario passed — when no compiler typechecks it. */
	private static function tree(a: String, b: String): Null<String> {
		final dir: String = CliFixture.writeTree('fixverifcoupled', [
			{ name: 'A.hx', source: a },
			{ name: 'B.hx', source: b },
			{ name: 'C.hx', source: C_SOURCE },
			{ name: 'Main.hx', source: MAIN_SOURCE },
			{ name: 'apq.json', source: CONFIG },
			{ name: 'check.hxml', source: HXML }
		]);
		if (CompilerOracle.typecheck('check.hxml', dir).match(Confirmed)) return dir;
		CliFixture.removeDir(dir);
		Assert.pass('haxe unavailable — skipped');
		return null;
	}

	/** One `lint --fix` run of the rule over the named files of `dir`; its stderr. */
	private static function fix(dir: String, names: Array<String>): String {
		return CliFixture.captureStderr(
			() -> Cli.run(['lint', '--fix', '--rule', 'prefer-read-only-array'].concat(names.map(name -> '$dir/$name')))
		);
	}
	#end

}
