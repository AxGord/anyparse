package unit.check;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.FixVerifier;
import anyparse.check.OracleRounds.OracleRoundSource;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.query.Cli;
import anyparse.query.OracleProvider.OracleOutcome;
import unit.cli.CliFixture;

/**
 * Edits in two files that compile only together, against the real compiler: a return type in `A` and the local in `B` that
 * receives it, through `apq lint --fix` of `prefer-read-only-array`, and a test check's blind rewrites through the
 * verifier, where a pair is accepted only after its batch split.
 */
@:nullSafety(Strict) final class FixVerifierCoupledFilesE2ETest extends Test {

	#if (sys || nodejs)
	private static final A_SOURCE: String = 'class A {\n\tpublic function new() {}\n\n\tpublic function checked():Array<Int>\n'
		+ '\t\treturn _c;\n\n\tfinal _c:Array<Int> = [];\n}\n';
	private static final B_SOURCE: String =
		'class B {\n\tpublic static function f(a:A) {\n\t\tfinal xs:Array<Int> = a.checked();\n\t\tfor (x in xs) trace(x);\n\t}\n}\n';
	private static final CONFIG: String =
		'{"compilerOracle":[{"hxml":"check.hxml"}],"resolutionRoots":["."],"rules":{"prefer-read-only-array":{"closedWorld":true}}}';
	private static final HXML: String = '-cp .\n-main Main\n';
	#end

	/**
	 * Two files whose edits each break the other alone land together although a rejected sibling splits the batch, in one
	 * round of their own; a second run on the same tree compiles nothing for the sibling the compiler rejected. The
	 * rewrite is a test check's, blind to types: a real rule that proves the sibling's edit wrong never offers it, and a
	 * batch of the pair alone lands without a coupled round.
	 */
	@:pin('control')
	@:killer('M-FIXCOUPLED-NEVER-REJUDGED')
	public function testAMutuallyCoupledPairLandsBesideARejectedSibling(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = tree([
			{ name: 'A.hx', source: 'class A {\n\n\tpublic static var v = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{
				name: 'B.hx',
				source: 'class B {\n\n\tpublic static var w = 1;\n\n\tpublic static function f() {\n\t\ttrace(A.v == w);\n\t}\n\n}\n'
			},
			{ name: 'C.hx', source: 'class C {\n\n\tpublic static var u = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{
				name: 'Main.hx',
				source: 'class Main {\n\n\tstatic function main() {\n\t\tfinal n:Int = C.u;\n\t\tA.f();\n\t\tB.f();\n\t\ttrace(n);\n\t}\n\n'
				+ '}\n'
			},
			{ name: 'apq.json', source: '{}' }
		]);
		if (dir == null) return;
		final first: FixVerifyResult = rewriteLiterals(dir);
		final spent: String = Std.string(first.rounds.map(round -> '${round.source}:${round.files}'));
		Assert.equals(3, first.rounds[0].files, 'all three stand in one batch: $spent');
		Assert.same(
			[2], [ for (round in first.rounds) if (round.source == OracleRoundSource.Coupled) round.files ],
			'the pair is judged coupled once: $spent'
		);
		Assert.same(['$dir/A.hx', '$dir/B.hx'], first.applied, 'the pair lands: $spent');
		Assert.same(['$dir/C.hx'], first.reverted.map(revert -> revert.file), 'the sibling that breaks Main is reverted: $spent');
		final second: FixVerifyResult = rewriteLiterals(dir);
		Assert.equals(0, second.rounds.length, 'the recorded rejection is not compiled again');
		Assert.isTrue(second.reverted[0].cause.match(OracleRecordedReject));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The return type and the local receiving it, alone in the run, are one batch accepted in one round. */
	public function testTheReturnTypeAndItsReceivingLocalLandInOneRound(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = tree([
			{ name: 'A.hx', source: A_SOURCE },
			{ name: 'B.hx', source: B_SOURCE },
			{ name: 'Main.hx', source: 'class Main {\n\tstatic function main() {\n\t\tB.f(new A());\n\t}\n}\n' },
			{ name: 'apq.json', source: CONFIG }
		]);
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
		final dir: Null<String> = tree([
			{ name: 'A.hx', source: 'class A {\n\n\tpublic static var v = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{
				name: 'B.hx',
				source: 'class B {\n\n\tpublic static var w:Int = 1;\n\n\tpublic static function f() {\n\t\tfinal n:Int = A.v;\n'
				+ '\t\tfinal m:Int = C.u;\n\t\ttrace(n + m + w);\n\t}\n\n}\n'
			},
			{ name: 'C.hx', source: 'class C {\n\n\tpublic static var u = 1;\n\n\tpublic static function f() {}\n\n}\n' },
			{ name: 'Main.hx', source: 'class Main {\n\n\tstatic function main() {\n\t\tA.f();\n\t\tB.f();\n\t\tC.f();\n\t}\n\n}\n' },
			{ name: 'apq.json', source: '{}' }
		]);
		if (dir == null) return;
		final result: FixVerifyResult = rewriteLiterals(dir);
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
	/** The files and their `check.hxml` as a tree, or null — with the scenario passed — when no compiler typechecks it. */
	private static function tree(files: Array<{ name: String, source: String }>): Null<String> {
		final dir: String = CliFixture.writeDir('fixverifcoupled', files.concat([{ name: 'check.hxml', source: HXML }]));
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

	/** The verifier's answer to the first literal `1` of `A`, `B` and `C` rewritten to a string, over the tree as it stands. */
	private static function rewriteLiterals(dir: String): FixVerifyResult {
		final files: Array<FileText> = [
			for (name in ['A', 'B', 'C']) { file: '$dir/$name.hx', source: File.getContent('$dir/$name.hx') }
		];
		return FixVerifier.verify(
			files, [new TestRiskyLiteralRewrite('"x"')],
			new HaxeQueryPlugin(), [{ hxml: 'check.hxml', dir: dir, defines: [] }], File.saveContent
		);
	}
	#end

}
