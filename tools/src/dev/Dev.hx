package dev;

import anyparse.query.cli.RetiredEnv;
import devkit.Args.UsageError;
import haxe.Exception;

using Lambda;

/** One subcommand of `Dev`. */
typedef Subcommand = { var name: String; var main: Array<String> -> Int; var usage: String; }

/**
 * `node bin/dev.js <subcommand> [args]` — the developer CLI over `devkit` (build: `haxe tools/dev.hxml`). Every
 * subcommand answers its exit status; a command line it cannot read exits 2 with its usage, and so does a tool it
 * needed that failed to run (`CommandFailed`).
 */
@:nullSafety(Strict) final class Dev {

	/**
	 * The knobs `dev` reads (`RetiredEnv`), the engine pin it hands the launchers it runs included: a retired `HXQ_` spelling of
	 * one, still set, stops every subcommand.
	 */
	public static final RETIRED_KNOBS: Array<String> = ['GATE_HOOK', 'LINT_WARN_HOOK', 'BIN'];

	/** Each subcommand with its entry and its usage line, in the order `--help` lists them. */
	private static final COMMANDS: Array<Subcommand> = [
		{ name: 'scrub-guard', main: ScrubGuard.main, usage: ScrubGuard.USAGE },
		{ name: 'clone-census', main: CloneCensus.main, usage: CloneCensus.USAGE },
		{ name: 'owner-overlap', main: OwnerOverlap.main, usage: OwnerOverlap.USAGE },
		{ name: 'squash-census', main: SquashCensus.main, usage: SquashCensus.USAGE },
		{ name: 'worker-build', main: WorkerBuild.main, usage: WorkerBuild.USAGE },
		{ name: 'shard', main: Shard.main, usage: Shard.USAGE },
		{ name: 'mutation-arm', main: MutationArm.main, usage: MutationArm.USAGE },
		{ name: 'mutation-check', main: MutationCheck.main, usage: MutationCheck.USAGE },
		{ name: 'mutation-verdict', main: MutationVerdict.main, usage: MutationVerdict.USAGE },
		{ name: 'mutant-accept', main: MutantLedger.main, usage: MutantLedger.USAGE },
		{ name: 'slice-gate', main: SliceGate.main, usage: SliceGate.USAGE },
		{ name: 'lint-new', main: LintNew.main, usage: LintNew.USAGE },
		{ name: 'lint-score', main: LintScore.main, usage: LintScore.USAGE },
		{ name: 'suite-impact', main: SuiteImpact.main, usage: SuiteImpact.USAGE },
		{ name: 'land', main: Land.main, usage: Land.USAGE },
		{ name: 'post-land', main: PostLand.main, usage: PostLand.USAGE },
		{ name: 'baseline-warm', main: BaselineWarm.main, usage: BaselineWarm.USAGE },
		{ name: 'arm-sweep', main: ArmSweep.main, usage: ArmSweep.USAGE },
		{ name: 'rule-code', main: RuleCode.main, usage: RuleCode.USAGE },
		{ name: 'rule-scope', main: RuleScope.main, usage: RuleScope.USAGE },
		{ name: 'slice-stats', main: SliceStats.main, usage: SliceStats.USAGE },
		{ name: 'token-audit', main: TokenAudit.main, usage: TokenAudit.USAGE },
		{ name: 'curator-report', main: CuratorReport.main, usage: CuratorReport.USAGE },
		{ name: 'exec-ledger', main: ExecLedgerCli.main, usage: ExecLedgerCli.USAGE },
		{ name: 'lint-heap', main: LintHeapLedger.main, usage: LintHeapLedger.USAGE },
		{ name: 'battery', main: Battery.main, usage: Battery.USAGE },
		{ name: 'base-engine', main: BaseEngine.main, usage: BaseEngine.USAGE },
		{ name: 'haxelib-pack', main: HaxelibPack.main, usage: HaxelibPack.USAGE },
		{ name: 'release-notes', main: ReleaseNotes.main, usage: ReleaseNotes.USAGE },
		{ name: 'release', main: Release.main, usage: Release.USAGE },
		{ name: 'parity', main: Parity.main, usage: Parity.USAGE },
		{ name: 'probe', main: Probe.main, usage: Probe.USAGE },

		{ name: 'decision', main: Decision.main, usage: Decision.USAGE },
		{ name: 'docs-gen', main: DocsGen.main, usage: DocsGen.USAGE },
		{ name: 'main-commit', main: MainCommit.main, usage: MainCommit.USAGE },
		{ name: 'main-push', main: MainPush.main, usage: MainPush.USAGE },
		{ name: 'main-pull', main: MainPull.main, usage: MainPull.USAGE },
		{ name: 'lessons-file', main: LessonsFile.main, usage: LessonsFile.USAGE },
		{ name: 'recon-facts', main: ReconFacts.main, usage: ReconFacts.USAGE },
		{ name: 'split-apply', main: SplitApply.main, usage: SplitApply.USAGE },
		{ name: 'cloud-brief', main: CloudBrief.main, usage: CloudBrief.USAGE },
		{ name: 'cloud-take', main: CloudTake.main, usage: CloudTake.USAGE },
		{ name: 'cloud-result', main: CloudResult.main, usage: CloudResult.USAGE },
		{ name: 'cloud-round', main: CloudRound.main, usage: CloudRound.USAGE },
		{ name: 'cloud-claim', main: CloudClaim.main, usage: CloudClaim.USAGE },
		{ name: 'sweep-lock', main: SweepLock.main, usage: SweepLock.USAGE },
		{ name: 'sibling-apply', main: SiblingApply.main, usage: SiblingApply.USAGE },
		{ name: 'tmp-lifecycle', main: Tmp.main, usage: Tmp.USAGE },
		{ name: 'fixture-cache', main: FixtureCacheCli.main, usage: FixtureCacheCli.USAGE },
		{ name: 'jvm-portability', main: JvmProbe.main, usage: JvmProbe.USAGE },
		{ name: 'typer-conformance', main: TyperConformance.main, usage: TyperConformance.USAGE },
		{ name: 'trap-fix-sweep', main: TrapFixSweep.main, usage: TrapFixSweep.USAGE },
		{ name: 'edge-diff', main: EdgeDiff.main, usage: EdgeDiff.USAGE },
		{ name: 'parse-prof', main: ParseProf.run, usage: ParseProf.USAGE },
		{ name: 'prof-top', main: ProfTop.main, usage: ProfTop.USAGE },
		{ name: 'bench-ab', main: BenchAb.main, usage: BenchAb.USAGE },
		{ name: 'lint-warn', main: LintWarn.main, usage: LintWarn.USAGE },
		{ name: 'gate-probe', main: HookProbe.gate, usage: HookProbe.GATE_USAGE },
		{ name: 'lint-warn-probe', main: HookProbe.lintWarn, usage: HookProbe.LINT_WARN_USAGE }
	];

	public static function main(): Void {
		final proc: js.node.Process = js.Node.process;
		// a reader that closed its end of the pipe early is not a tool failure: exit quietly instead of a raw stack
		function epipeQuiet(err: js.lib.Error): Void {
			if (Reflect.field(err, 'code') == 'EPIPE')
				proc.exit(0)
			else
				throw err;
		}
		proc.stdout.on('error', epipeQuiet);
		proc.stderr.on('error', epipeQuiet);
		// set the status and let node exit by itself: `process.exit` can cut off output still being written to a pipe
		proc.exitCode = run(Sys.args());
	}

	/** Run the subcommand `argv[0]` over the rest of `argv`; answers the exit status. */
	public static function run(argv: Array<String>): Int {
		final retired: Null<String> = RetiredEnv.refusal(RETIRED_KNOBS, Sys.getEnv);
		if (retired != null) {
			Sys.stderr().writeString('dev: $retired\n');
			return 2;
		}
		final name: Null<String> = argv[0];
		if (name == null || name == '--help' || name == '-h') {
			Sys.println(usage());
			return name == null ? 2 : 0;
		}
		final command: Null<Subcommand> = COMMANDS.find(c -> c.name == name);
		if (command == null) {
			Sys.stderr().writeString('dev: unknown subcommand $name\n${usage()}\n');
			return 2;
		}
		final rest: Array<String> = argv.slice(1);
		if (!rest.contains('--help') && !rest.contains('-h')) return try {
			command.main(rest);
		} catch (exception: UsageError) {
			Sys.stderr().writeString('dev $name: ${exception.message}\n${command.usage}\n');
			2;
		} catch (exception: Exception) {
			// a tool it needed failed to run (`CommandFailed`), or an input it could not read
			Sys.stderr().writeString('dev $name: ${exception.message}\n');
			2;
		};
		Sys.println(command.usage);
		return 0;
	}

	private static function usage(): String {
		return 'usage: node bin/dev.js <subcommand> [args]\n' + COMMANDS.map(c -> '  ${c.usage}').join('\n');
	}

}
