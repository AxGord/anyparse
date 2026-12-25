package unit.dev;

import dev.GateTree;
import dev.PrivateDeclaration;
import dev.ScrubRow;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.Summary.Outcome;
import devkit.Summary.Step;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** The `scrub` row of the slice gate: what it says of the tree scan and the range scan of `scrub-guard`. */
@:nullSafety(Strict) final class ScrubRowTest extends Test {

	private static final UNCONFIGURED: String = 'scrub-guard: no token list, nothing checked\n';

	private var _declared: String = '';

	public function setup(): Void {
		_declared = Sys.getEnv(PrivateDeclaration.VAR) ?? '';
		Sys.putEnv(PrivateDeclaration.VAR, '');
	}

	public function teardown(): Void {
		Sys.putEnv(PrivateDeclaration.VAR, _declared);
	}

	@:pin('control')
	@:killer('M-SCRUB-ROW-UNCONFIGURED-FIRST')
	public function testAFailingRangeIsFailedEvenWhenTheTreeScanHadNoList(): Void {
		Assert.isTrue(ScrubRow.verdict(run(0, UNCONFIGURED), run(1, '')).match(Failed(_)));
		Assert.isTrue(ScrubRow.verdict(run(1, ''), run(0, '')).match(Failed(_)));
	}

	public function testAFailingRangeIsFailedEvenWhenNothingPrivateIsDeclared(): Void {
		Sys.putEnv(PrivateDeclaration.VAR, 'none');
		Assert.isTrue(ScrubRow.verdict(run(0, UNCONFIGURED), run(1, '')).match(Failed(_)));
	}

	public function testACleanPairIsSkippedWithoutAListWhenNothingPrivateIsDeclared(): Void {
		Sys.putEnv(PrivateDeclaration.VAR, 'none');
		Assert.same(Outcome.Skipped(PrivateDeclaration.NOTE), ScrubRow.verdict(run(0, UNCONFIGURED), run(0, '')));
		Assert.isTrue(ScrubRow.verdict(run(0, 'scrub-guard: 0 match(es)\n'), run(0, '')).match(Passed));
	}

	public function testACleanPairIsNotRunWithoutAListAndPassedWithOne(): Void {
		Assert.isTrue(ScrubRow.verdict(run(0, UNCONFIGURED), run(0, '')).match(NotRun(_)));
		Assert.isTrue(ScrubRow.verdict(run(0, 'scrub-guard: 0 match(es)\n'), run(0, '')).match(Passed));
	}

	public function testTheRowReadsTheTreeAndTheRangeAndQuotesTheOneThatFailed(): Void {
		final clean: Step = row('');
		Assert.same(Outcome.Passed, clean.outcome);
		Assert.stringContains('HEAD clean', clean.note);
		Assert.stringContains('tree and', clean.note);
		for (red in ['tree', 'range']) {
			final found: Step = row(red);
			Assert.isTrue(found.outcome.match(Failed(_)), red);
			Assert.stringContains('a name in the $red', found.excerpt.join('\n'));
		}
		final bare: Step = row('bare');
		Assert.isTrue(bare.outcome.match(NotRun(_)));
		Assert.stringContains('clean of home paths only', bare.note);
	}

	public function testABaseMainDoesNotHoldFailsTheRowBeforeAnyScan(): Void {
		final stale: Step = row('', 'HEAD');
		Assert.isTrue(stale.outcome.match(Failed(_)));
		Assert.stringContains('is not an ancestor of main', '${stale.outcome}');
	}

	private static function run(status: Int, err: String): Result {
		return new Result('scrub-guard', {
			status: status,
			out: '',
			err: err,
			failure: '',
			overflowed: false
		});
	}

	/**
	 * The row over a slice of one commit on `main`, measured against `base`, whose `scrub-guard` finds what `finding` says: a name in
	 * the `tree` or in the `range`, `bare` for no token list, or nothing.
	 */
	private static function row(finding: String, base: String = 'main'): Step {
		return TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			FileSystem.createDirectory(dir.file('repo/bin'));
			File.saveContent(dir.file('repo/bin/dev.js'), 'const at = process.argv.includes("--range") ? "range" : "tree";
if (at === "$finding") { console.error("a name in the " + at); process.exit(1); }
if ("$finding" === "bare") console.error("${UNCONFIGURED.trim()}");
');
			for (words in [
				['init', '-q', '-b', 'main'],
				['add', '.'],
				['commit', '-q', '-m', 'base'],
				['checkout', '-q', '-b', 'slice'],
				['commit', '-q', '--allow-empty', '-m', 'slice']
			]) cmd('git -c user.name=scrub -c user.email=scrub@example.com -c commit.gpgsign=false -C $repo $words').run().check();
			final gate: GateTree = new GateTree({
				tree: repo,
				logs: dir.path,
				baseline: false,
				base: cmd('git -C $repo rev-parse $base').text().trim(),
				frozen: [],
				infra: [],
				arms: [],
				allow: [],
				allowArms: [],
				noArms: false,
				threads: null,
				run: 'r'
			});
			gate.summary.time('scrub', ScrubRow.outcome.bind(gate));
			gate.summary.steps()[0];
		});
	}

}
