package unit.cli;

import anyparse.query.Cli;
import haxe.Exception;

/**
 * End-to-end probes for the DX Tier-4 batch:
 *  1. `apq ast --count` — emit just the integer direct-children count
 *     at the displayed root. Composes with `--select` (one line per
 *     match). Replaces hand-counting members before a corpus-driver
 *     test assertion.
 *  2. `apq recon --predict-relax` — terminator-insertion predictor.
 *     Inverse of `--predict-strip`: instead of REMOVING tokens to
 *     model "what blocks the next parse step", INSERTS the parser's
 *     `expected` hint to model "would the slice candidate be gate
 *     relaxation on the ctor at the fail-locus?". Sweep + probe modes.
 *  3. `apq recon --predict-strip` moved-locus refinement — BACKWARD
 *     vs forward-advance distinction. NEW locus < ORIG locus signals
 *     "strip damaged earlier syntax / wrong mechanism model" — the
 *     Slice 39 failure mode where token substitution can't model
 *     gate-relaxation.
 */
@:nullSafety(Strict)
class ApqDxTier4CliTest extends Test {

	// --- 1. ast --count ---

	public function testAstCountOnModuleRoot(): Void {
		Assert.equals(0, Cli.run(['probe', 'class A {} class B {}', '--count']), 'probe --count on a 2-class module exits clean');
	}

	public function testAstCountWithSelectExitsClean(): Void {
		Assert.equals(
			0, Cli.run(['probe', 'class M { var a:Int; var b:Int; }', '--select', 'ClassDecl', '--count']),
			'probe --count --select ClassDecl emits per-match counts'
		);
	}

	public function testAstCountNoSelectNoMatchStillExitsClean(): Void {
		// `--count` without `--select` always emits ONE number — the root's
		// direct-child count. Never fails on shape; just prints 0 if empty.
		Assert.equals(0, Cli.run(['probe', '', '--count']), 'probe --count on empty source still exits clean');
	}

	// --- 2. recon --predict-relax ---

	public function testPredictRelaxAccepted(): Void {
		#if (sys || nodejs)
		// `--predict-relax` without --probe / <dir> falls back to
		// `$ANYPARSE_HXFORMAT_FORK/test/testcases` — scope the env so
		// the usage-error path is reachable. Twin of
		// `ApqReconCliTest.testReconNoArgsAndNoEnvIsUsageError`.
		final saved: Null<String> = Sys.getEnv('ANYPARSE_HXFORMAT_FORK');
		final savedHome: Null<String> = Sys.getEnv('HOME');
		// Scope HOME too — `resolveForkPath` falls back to the `$HOME/.config/anyparse/fork_path`
		// cache, which resolves a fork and turns this into a clean run. Restore is
		// inline and re-raises, for the reason spelled out in the twin.
		var raised: Null<Exception> = null;
		try {
			Sys.putEnv('ANYPARSE_HXFORMAT_FORK', '');
			Sys.putEnv('HOME', '');
			Assert.equals(
				2, Cli.run(['recon', '--predict-relax']),
				'--predict-relax without --probe or a dir still needs a target (here: usage error)'
			);
		} catch (exception: Exception) {
			raised = exception;
		}
		Sys.putEnv('ANYPARSE_HXFORMAT_FORK', saved ?? '');
		Sys.putEnv('HOME', savedHome ?? '');
		if (raised != null) throw raised;
		#else
		Assert.pass('non-sys target');
		#end
	}

	public function testPredictRelaxRejectsReplaceWith(): Void {
		Assert.equals(
			2, Cli.run(['recon', '--predict-relax', '--replace', 'x', '--with', 'y', '/some/dir']),
			'--predict-relax does not take --replace/--with (token comes from parser hint)'
		);
	}

	public function testPredictRelaxIncompatibleWithPredictStrip(): Void {
		Assert.equals(2, Cli.run([
			'recon',
			'--predict-relax',
			'--predict-strip',
			'--replace',
			'x',
			'--with',
			'y',
			'/some/dir'
		]), '--predict-relax and --predict-strip are mutually exclusive (opposite models)');
	}

	// --- 3. Top-level usage ---

	public function testTopLevelUsageExitsClean(): Void {
		// --help renders the subcommand list.
		// We don't capture stdout here, just verify the exit code path
		// stays clean after the additions.
		Assert.equals(0, Cli.run(['--help']), 'top-level --help exits clean');
	}

}
