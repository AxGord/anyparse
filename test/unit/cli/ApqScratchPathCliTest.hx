package unit.cli;

#if (sys || nodejs)
import sys.FileSystem;
#end
import anyparse.query.Cli;
import haxe.Exception;

/**
 * A command that used to answer one worker with another worker's data, because the
 * path it read was named once for the whole machine.
 *
 * This is the same defect class already closed for `apq probe`, and the reason it is
 * worth its own suite is that the failure has no symptom: both processes exit 0 and
 * both answers look right.
 *
 * `apq test-summary` with no positional source read the constant `/tmp/test.out`.
 * On the pre-fix binary, two workers each writing their own suite log there and
 * each summarising it read a transcript they had not written in about half the
 * rounds, every one at exit 0 — and once BOTH read a TORN interleave that neither
 * had written.
 * The fix is NOT a per-process path: a transcript is written by a different
 * process, so nothing this one knows about itself can name it. `$APQ_TEST_OUT` or
 * a usage error.
 *
 * `$TMPDIR` is NOT what separates two workers and no fixture here may assume it is: on
 * macOS every process of one user inherits the same `/var/folders/…/T` (verified equal to
 * `getconf DARWIN_USER_TEMP_DIR`), so the child-process fixtures hand both children ONE
 * root on purpose.
 */
@:nullSafety(Strict)
class ApqScratchPathCliTest extends Test {

	/** The env var `apq test-summary` reads when no positional source is given. */
	private static final TRANSCRIPT_ENV: String = 'APQ_TEST_OUT';

	/**
	 * No positional and no `$TRANSCRIPT_ENV` is a USAGE error, not a fallback.
	 *
	 * The fallback is the whole defect: a path default here can only ever be a constant,
	 * since the file is written by a different process, and a constant is what handed one
	 * worker another's transcript.
	 */
	@:pin('control')
	@:killer('M-TEST-SUMMARY-GLOBAL-DEFAULT')
	public function testTestSummaryWithoutASourceOrTheEnvVarIsAUsageError(): Void {
		#if (sys || nodejs)
		final stash: Null<String> = Sys.getEnv(TRANSCRIPT_ENV);
		var code: Int = -1;
		var err: String = '';
		var raised: Null<Exception> = null;
		try {
			Sys.putEnv(TRANSCRIPT_ENV, null);
			// Captured rather than printed: the refusal is three lines, and the suite's own
			// transcript is what `apq test-summary` is later asked to count.
			err = CliFixture.captureStderr(() -> code = Cli.run(['test-summary']));
		} catch (exception: Exception) {
			raised = exception;
		}
		Sys.putEnv(TRANSCRIPT_ENV, stash);
		if (raised != null) throw raised;
		Assert.equals(2, code, 'no source and no $TRANSCRIPT_ENV must be a usage error, never a machine-global default');
		Assert.isTrue(err.indexOf(TRANSCRIPT_ENV) != -1, 'and the refusal must name the env var, got: $err');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * `$TRANSCRIPT_ENV` names the transcript, and the counts line names it back.
	 *
	 * Asserting the PATH in the output as well as the counts is what makes this
	 * discriminate: a machine-global default reachable at the same moment would still
	 * produce a plausible counts line, and only the source it names says which file
	 * answered.
	 */
	@:pin('control')
	@:killer('M-TEST-SUMMARY-GLOBAL-DEFAULT')
	public function testTestSummaryReadsTheTranscriptTheEnvVarNames(): Void {
		#if (sys || nodejs)
		final path: String = CliFixture.writeAs('scratch_transcript', 'log', '  testAlpha: OK .\n  testBeta: OK .\n  testGamma: OK .\n');
		final stash: Null<String> = Sys.getEnv(TRANSCRIPT_ENV);
		var code: Int = -1;
		var out: String = '';
		var raised: Null<Exception> = null;
		try {
			Sys.putEnv(TRANSCRIPT_ENV, path);
			out = CliFixture.captureStdout(() -> code = Cli.run(['test-summary']));
		} catch (exception: Exception) {
			raised = exception;
		}
		Sys.putEnv(TRANSCRIPT_ENV, stash);
		FileSystem.deleteFile(path);
		if (raised != null) throw raised;
		Assert.equals(0, code, 'the env-named transcript is read');
		Assert.isTrue(out.indexOf('3 tests / 3 assertions') != -1, 'the counts come from the env-named transcript, got: $out');
		Assert.isTrue(out.indexOf(path) != -1, 'and the report names the file it actually read, got: $out');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Three `test-summary` PROCESSES under ONE shared temp root: two handed their own
	 * transcript read their own, and one handed none refuses instead of reaching for a
	 * machine-global file.
	 *
	 * `guard`, not `control`, for TWO independent reasons and either alone is enough. The
	 * one recorded for `apq probe`: `dev mutation-check` builds an arm's slot with
	 * `haxe test-js-common.hxml` — the runner only — and `bin/` is gitignored, so the
	 * fresh worktree has no `bin/apq.js` and this method takes its not-built branch. The
	 * one it did not: even WITH an engine there a child runs a PRE-BUILT binary, so a cut
	 * to `src/` could not reach it anyway. The two in-process fixtures above are what kill
	 * `M-TEST-SUMMARY-GLOBAL-DEFAULT`; this one is what proves the fix end to end.
	 *
	 * `engineOrSkip` names `bin/apq.js` and deliberately does NOT honour `$HXQ_BIN`: in an
	 * arm's harness that variable points at the UNMUTATED engine, so honouring it would make
	 * the fixture do real work against the wrong binary and report it as a pass.
	 */
	@:pin('guard')
	public function testThreeTestSummaryProcessesUnderOneTempRootEachAnswerFromTheirOwnSource(): Void {
		#if nodejs
		final engine: Null<String> = CliFixture.engineOrSkip();
		if (engine == null) return;
		final shared: String = CliFixture.writeDir('scratch_ts_shared', [
			{ name: 'a.log', source: '  testA1: OK .\n  testA2: OK .\n' },
			{ name: 'b.log', source: '  testB1: OK .\n  testB2: OK .\n  testB3: OK .\n  testB4: OK .\n' }
		]);
		final a: js.node.ChildProcess.ChildProcessSpawnSyncResult = spawnTestSummary(engine, shared, '$shared/a.log');
		final b: js.node.ChildProcess.ChildProcessSpawnSyncResult = spawnTestSummary(engine, shared, '$shared/b.log');
		final none: js.node.ChildProcess.ChildProcessSpawnSyncResult = spawnTestSummary(engine, shared, null);
		Assert.equals(0, a.status, 'the first process exits clean');
		Assert.equals(0, b.status, 'the second process exits clean');
		Assert.isTrue(text(a.stdout).indexOf('2 tests / 2 assertions') != -1, 'the first reads its OWN transcript, got: ${text(a.stdout)}');
		Assert.isTrue(
			text(b.stdout).indexOf('4 tests / 4 assertions') != -1, 'the second reads its OWN transcript, got: ${text(b.stdout)}'
		);
		Assert.equals(2, none.status, 'a process handed no source refuses rather than reading a machine-global file');
		Assert.isTrue(text(none.stderr).indexOf(TRANSCRIPT_ENV) != -1, 'and the refusal names the env var, got: ${text(none.stderr)}');
		CliFixture.removeDir(shared);
		#else
		Assert.pass('non-nodejs target');
		#end
	}

	#if nodejs
	/** `node bin/apq.js test-summary` under `tmpRoot`, with `$TRANSCRIPT_ENV` set to `transcript` or cleared. */
	private function spawnTestSummary(
		engine: String, tmpRoot: String, transcript: Null<String>
	): js.node.ChildProcess.ChildProcessSpawnSyncResult {
		return spawn(engine, ['test-summary'], tmpRoot, TRANSCRIPT_ENV, transcript);
	}

	/**
	 * One CLI child with `TMPDIR` / `TEMP` overridden and one env var either set or DELETED.
	 *
	 * Deleted rather than left alone: a value inherited from the suite process would answer
	 * the child that is meant to have none, and the fixture would then pass for a reason
	 * unrelated to what it asserts.
	 */
	private function spawn(
		engine: String, argv: Array<String>, tmpRoot: String, key: String, value: Null<String>
	): js.node.ChildProcess.ChildProcessSpawnSyncResult {
		final env: Any = {};
		for (name => existing in Sys.environment()) Reflect.setField(env, name, existing);
		Reflect.setField(env, 'TMPDIR', tmpRoot);
		Reflect.setField(env, 'TEMP', tmpRoot);
		if (value != null)
			Reflect.setField(env, key, value)
		else
			Reflect.deleteField(env, key);
		return js.node.ChildProcess.spawnSync('node', [engine].concat(argv), cast { encoding: 'utf8', env: env });
	}

	/** A spawn stream field (Buffer or String under utf8) as a String. */
	private function text(value: Dynamic): String { // noqa: avoid-dynamic
		return value == null ? '' : '$value';
	}
	#end

}
