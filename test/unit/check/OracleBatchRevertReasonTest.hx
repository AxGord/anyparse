package unit.check;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.LintConfig.OracleConfig;
import anyparse.query.OracleProvider.OracleOutcome;
import anyparse.query.cli.command.LintFixVerify;
import unit.cli.CliFixture;

/**
 * The four rollback CAUSES `Cli.verifyOracleBatch` distinguishes, each driven by canned oracle
 * verdicts. They are environment-shaped — a compiler that will not launch, an error text naming
 * no candidate, a batch that never settles — so no fixture can stage them against a real haxe;
 * the batch takes its oracle as a parameter for exactly this, as `TypeOracle` does elsewhere.
 *
 * Every scenario also asserts the DISK: a reverted candidate must hold its `before` text and an
 * applied one its `after`, because a verdict that reports the right reason while leaving the
 * wrong bytes behind is the failure that matters.
 */
@:access(anyparse.query.Cli) class OracleBatchRevertReasonTest extends Test {

	public function new() {
		super();
	}

	/** A rejection that NAMES a candidate reverts that one and keeps the rest once the batch settles. */
	@:pin('control')
	@:killer('M-ASSISTED-ROUND-WAVE-SIZE')
	public function testCompilerRejectedRevertsTheNamedFile(): Void {
		#if (sys || nodejs)
		final dir: String = makeDir(3);
		final candidates: Array<{ file: String, before: String, after: String }> = batch(dir, 3);
		final judged: Array<Int> = [];
		final result = LintFixVerify.verifyOracleBatch(
			candidates, oracles(dir), canned([Rejected('$dir/f1.hx:1: characters 1-2 : boom'), Confirmed], judged)
		);
		Assert.equals('[3,2]', Std.string(judged), 'each pass judges only the candidates not yet reverted');
		Assert.equals('compiler rejected', result.reason);
		Assert.same(['$dir/f1.hx'], result.reverted);
		Assert.equals(2, result.applied.length);
		Assert.equals('before 1\n', File.getContent('$dir/f1.hx'));
		Assert.equals('after 0\n', File.getContent('$dir/f0.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A rejection naming NO candidate cannot be narrowed, so the whole batch rolls back. */
	public function testRejectionNamingNoCandidateRevertsAll(): Void {
		#if (sys || nodejs)
		final dir: String = makeDir(2);
		final result = LintFixVerify.verifyOracleBatch(
			batch(dir, 2), oracles(dir), canned([Rejected('some/other/File.hx:1: characters 1-2 : boom')])
		);
		Assert.equals('compiler rejected, no file named', result.reason);
		Assert.equals(2, result.reverted.length);
		Assert.equals(0, result.applied.length);
		Assert.equals('before 0\n', File.getContent('$dir/f0.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The batch blames a file the way the safe pass does (`LintFixSafePass.blames`): a same-named file in another
	 * directory is a different file, a warning is not why the build failed, and a pretty-reported error is read through
	 * its ANSI badge. The batch's own reader matched by basename, read no badge and counted warnings, so it reverted the
	 * two files the compiler did not blame and kept the one it did.
	 */
	@:pin('control')
	@:killer('M-BLAMES-BASENAME')
	public function testTheBatchBlamesTheFileTheCompilerNames(): Void {
		#if (sys || nodejs)
		final dir: String = makeDir(3);
		final esc: String = String.fromCharCode(27);
		final errors: String = 'other/f0.hx:1: characters 1-2 : boom\n$dir/f1.hx:2: characters 1-2 : Warning : deprecated\n'
			+ '$esc[30;41m ERROR $esc[0m $dir/f2.hx:1: characters 1-2 : boom';
		final result: OracleBatchResult = LintFixVerify.verifyOracleBatch(
			batch(dir, 3), oracles(dir), canned([Rejected(errors), Confirmed])
		);
		Assert.same(['$dir/f2.hx'], result.reverted);
		Assert.equals(2, result.applied.length);
		Assert.equals('before 2\n', File.getContent('$dir/f2.hx'));
		Assert.equals('after 0\n', File.getContent('$dir/f0.hx'));
		Assert.equals('after 1\n', File.getContent('$dir/f1.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A compiler that never ran says nothing about the edits, so none of them may stand. */
	public function testUnavailableOracleRevertsAll(): Void {
		#if (sys || nodejs)
		final dir: String = makeDir(2);
		final result = LintFixVerify.verifyOracleBatch(batch(dir, 2), oracles(dir), canned([Unavailable('no haxe')]));
		Assert.equals('oracle unavailable', result.reason);
		Assert.equals(2, result.reverted.length);
		Assert.equals('before 1\n', File.getContent('$dir/f1.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** One fresh culprit per pass outlasts the pass budget; the batch gives up and rolls everything back. */
	public function testNonConvergentBatchRevertsAll(): Void {
		#if (sys || nodejs)
		final dir: String = makeDir(8);
		final result = LintFixVerify.verifyOracleBatch(
			batch(dir, 8), oracles(dir), canned([ for (k in 0...8) Rejected('$dir/f$k.hx:1: characters 1-2 : boom') ])
		);
		Assert.equals('not converged in 6 passes', result.reason);
		Assert.equals(8, result.reverted.length);
		Assert.equals(0, result.applied.length);
		Assert.equals('before 7\n', File.getContent('$dir/f7.hx'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** Canned verdicts, consumed one per typecheck; the last one repeats once the list runs out. */
	private static function canned(
		outcomes: Array<OracleOutcome>, ?judged: Array<Int>
	): (configs: Array<OracleConfig>, candidates: Int) -> OracleOutcome {
		var at: Int = 0;
		return (_, candidates) -> {
			judged?.push(candidates);
			final i: Int = at < outcomes.length ? at : outcomes.length - 1;
			at++;
			return outcomes[i];
		};
	}

	/** The one configuration these fixtures declare — the canned oracle never reads it. */
	private static function oracles(dir: String): Array<OracleConfig> {
		return [{ hxml: 'check.hxml', dir: dir, defines: [] }];
	}

	/** `n` candidates named `f0.hx`…, each rewritten from `before <k>` to `after <k>`. */
	private static function batch(dir: String, n: Int): Array<{ file: String, before: String, after: String }> {
		return [ for (k in 0...n) { file: '$dir/f$k.hx', before: 'before $k\n', after: 'after $k\n' } ];
	}

	private static function makeDir(n: Int): String {
		return CliFixture.writeDir('orbatch', [ for (k in 0...n) { name: 'f$k.hx', source: 'before $k\n' } ]);
	}
	#end

}
