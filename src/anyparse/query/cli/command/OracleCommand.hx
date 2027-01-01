package anyparse.query.cli.command;

import anyparse.check.ConfigDisagreement;
import anyparse.check.ConfigNotes;
import anyparse.check.LintConfig;
import anyparse.query.ExitCode.*;
import anyparse.query.GrammarPlugin;
import anyparse.query.OracleProvider;
import haxe.io.Path;

/**
 * `apq oracle` — typecheck the project once and record the verdict for lint.
 *
 * A READ-ONLY command: it reports and never writes.
 */
@:nullSafety(Strict) final class OracleCommand implements CliCommand {

	public function new() {}

	public function name(): String {
		return 'oracle';
	}

	public function summary(): String {
		return 'Typecheck the project once and record the verdict for lint';
	}

	public function flags(): CliFlags {
		return new CliFlags(['--facts', '--forget-rejects'], []);
	}

	public function run(args: Array<String>, ctx: CliContext): Int {
		return runOracle(args, ctx.ledger);
	}

	public function usage(): Void {
		printOracleUsage();
	}

	/**
	 * `apq oracle <scope>` — run the compiler oracle ONCE, cold, and record its verdict under
	 * the current content fingerprint, so a following `apq lint` reuses it instead of
	 * typechecking the same tree a second time. It cannot lie: the compiler ALWAYS runs, and
	 * nothing is recorded that was not observed. A tree that moves between the two commands
	 * simply misses the fingerprint and recompiles. Under `--facts` the compile is the one that
	 * writes the typed facts, and a configuration whose facts are stored already is not compiled
	 * again: its verdict is the one the compile that wrote them observed. A build whose one compile
	 * cannot answer for both, such as an hxml of several arms, stores no facts: it is compiled again
	 * for its verdict, on every such run and by a lint that asks the facts.
	 *
	 * The scope is there to locate the project's `apq.json` exactly as `lint` does; without
	 * a `compilerOracle` key the command is inert and exits 0, again exactly like `lint`.
	 */
	private static function runOracle(args: Array<String>, ledger: RunLedger): Int {
		var lang: String = 'haxe';
		var forget: Bool = false;
		var facts: Bool = false;
		final specs: Array<String> = [];
		for (arg in new OracleCommand().flags().walk(args)) {
			final a: String = arg.token;
			switch arg.flag {
				case '--lang':
					// hxq shim auto-injects --lang haxe; the scope is resolved through the same
					// helper `lint` uses, so accept + consume the value to keep shim invariance.
					lang = arg.value();
				case '--facts':
					facts = true;
				case '--forget-rejects':
					forget = true;
				case '-h', '--help':
					printOracleUsage();
					return EXIT_OK;
				case null:
					if (a.startsWith('-')) {
						CliIo.stderr('apq oracle: unknown option "$a"\n');
						printOracleUsage();
						return EXIT_USAGE;
					}
					specs.push(a);
			}
		}
		if (specs.length == 0) {
			CliIo.stderr('apq oracle: expected <scope> (one or more file/dir/glob specs)\n');
			printOracleUsage();
			return EXIT_USAGE;
		}
		final paths: Array<String> = CliArgs.resolveInputPaths(lang, specs).paths;
		if (paths.length == 0) {
			CliIo.stderr('apq oracle: ${CliArgs.noFilesMatched(lang, specs)}\n');
			return EXIT_RUNTIME;
		}
		// `lint` over the same scope asks the FIRST path's builds, so those are the verdicts worth recording; a scope
		// whose roots name other builds is told so, in `lint`'s own words, rather than silently judged by the first.
		final configByDir: Map<String, LintConfig> = [];
		final notes: Array<ConfigNote> = [];
		function resolveConfig(file: String): LintConfig {
			final dir: String = Path.directory(file);
			final cached: Null<LintConfig> = configByDir[dir];
			if (cached != null) return cached;
			final discovered: LintConfig = LintConfig.discover(file, notes);
			configByDir[dir] = discovered;
			return discovered;
		}
		final plugin: GrammarPlugin = CliArgs.pickPlugin(lang);
		final compiler: OracleProvider = OracleProviders.of(plugin);
		ConfigDisagreement.warnOracle(compiler, resolveConfig, paths, notes);
		final oracles: Array<OracleConfig> = resolveConfig(paths[0]).compilerOracles(compiler, notes);
		ConfigNotes.say(ledger, notes, CliIo.stderr);
		// asked for, never implied: a typecheck of the tree changes no input of a recorded rejection
		if (forget) compiler.forgetRejects(oracles);
		if (oracles.length > 0) return recordOracleVerdicts(compiler, oracles, facts ? plugin : null);
		CliIo.stderr('apq oracle: no compilerOracle configured for ${specs.join(', ')} — nothing to typecheck\n');
		return EXIT_OK;
	}

	/**
	 * Every configuration recorded, and a non-zero exit when ANY of them does not typecheck.
	 *
	 * All of them rather than up to the first rejection: the point of the command is to leave a
	 * verdict for each configuration the following `lint` will ask about, and a run that stopped
	 * early would leave the rest to recompile. The compiles overlap (`CompilerOracle.typecheckEach`);
	 * each fingerprint is taken BEFORE them, since it describes the input the compiler is about to
	 * read. A configuration whose `generate` command failed is reported unavailable and records nothing.
	 * With `factsGrammar`, the grammar of a `--facts` run, the verdicts are those of `typecheckStoringFacts`.
	 */
	private static function recordOracleVerdicts(
		compiler: OracleProvider, oracles: Array<OracleConfig>, factsGrammar: Null<GrammarPlugin>
	): Int {
		final prepared: PreparedOracles = compiler.prepareBuilds(oracles);
		for (note in prepared.notes) CliIo.stderr('apq oracle: compilerOracle $note\n');
		final ready: Array<OracleConfig> = prepared.oracles;
		// one read of each source across every configuration, before the compiles and again after them
		final before: Map<String, String> = [];
		final after: Map<String, String> = [];
		final fingerprints: Array<Null<String>> = ready.map(
			oracle -> oracle.unavailable == null ? compiler.fingerprint(oracle.hxml, oracle.dir, oracle.defines, before) : null
		);
		// the compiles print what they parse, so a verdict is kept only when each file it read is one the fingerprint hashed
		final readings: Array<OracleReading> = factsGrammar == null
			? compiler.typecheckEachReading(ready, false)
			: typecheckStoringFacts(compiler, ready, factsGrammar);
		var exit: Int = EXIT_OK;
		final answered: Array<OracleOutcome> = [];
		for (i in 0...ready.length) {
			final oracle: OracleConfig = ready[i];
			final outcome: OracleOutcome = readings[i].outcome ?? Unavailable('the typecheck was cancelled');
			answered.push(outcome);
			final fingerprint: Null<String> = fingerprints[i];
			final stored: Bool = fingerprint != null && compiler.storeVerdictIfUnchanged(
				oracle.hxml, oracle.dir, fingerprint, outcome, oracle.defines, after, readings[i].parsed
			);
			if (reportOracleRun(compiler, oracle, outcome) != EXIT_OK) exit = EXIT_RUNTIME;
			if (fingerprint == null && !outcome.match(Unavailable(_)))
				CliIo.stderr('apq oracle: no fingerprint for ${compiler.describeOracle(oracle)} — the verdict was not recorded\n');
			else if (fingerprint != null && !stored)
				CliIo.stderr(
					'apq oracle: the compile input of ${compiler.describeOracle(oracle)}'
					+ ' changed during the typecheck — the verdict was not recorded\n'
				);
		}
		CliIo.stderr(verdictSummary(answered));
		// the compiles are done: another run may regenerate these builds now
		compiler.releaseBuilds(ready);
		return exit;
	}

	/** One stderr line per configuration's `apq oracle` outcome, plus the exit status that goes with it. */
	private static function reportOracleRun(compiler: OracleProvider, oracle: OracleConfig, outcome: OracleOutcome): Int {
		final named: String = compiler.describeOracle(oracle);
		switch outcome {
			case Confirmed:
				CliIo.stderr('apq oracle: $named typechecks — verdict recorded (lint will not recompile an unchanged tree)\n');
			case Unavailable(reason):
				CliIo.stderr('apq oracle: $named unavailable — $reason (nothing recorded)\n');
			case Rejected(errors):
				CliIo.stderr('apq oracle: $named does NOT typecheck:\n$errors\n');
				return EXIT_RUNTIME;
		}
		return EXIT_OK;
	}

	private static function printOracleUsage(): Void {
		CliIo.sysPrint('Usage: apq oracle [options] <scope>\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Typecheck the project ONCE, cold, and record the verdict under a content\n');
		CliIo.sysPrint('fingerprint of the whole compile input — every hxml in the include chain and\n');
		CliIo.sysPrint('every .hx on the classpath the compiler itself names. A later `apq lint`\n');
		CliIo.sysPrint('re-derives that fingerprint and reuses the verdict only while it still\n');
		CliIo.sysPrint('matches, so an edited tree is recompiled rather than trusted.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Without --facts the compiler ALWAYS runs here, and no flag records a verdict\n');
		CliIo.sysPrint('nobody observed. The scope only locates the project apq.json; without a\n');
		CliIo.sysPrint('`compilerOracle` key the command is inert. Exit 0 when the build typechecks\n');
		CliIo.sysPrint('or the oracle could not run, 1 when it does not typecheck, 2 on usage. The\n');
		CliIo.sysPrint('last stderr line counts both: `N of M configuration(s) typecheck, R do NOT,\n');
		CliIo.sysPrint('U UNAVAILABLE` — read it, not the status, to know every one was confirmed.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('The rejections `apq lint --fix` recorded for this project stand (a candidate\n');
		CliIo.sysPrint('fix the compiler refused is skipped on later runs while its file, the files\n');
		CliIo.sysPrint('the errors named and the build inputs are unchanged). --forget-rejects drops\n');
		CliIo.sysPrint('them: use it after repairing a cause the compiler errors did not name.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('A configuration with a `generate` command has it run first when its hxml is\n');
		CliIo.sysPrint('stale; the configurations then compile concurrently (APQ_ORACLE_PARALLEL=<n>).\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('With --facts each configuration is compiled ONCE for its verdict and for the\n');
		CliIo.sysPrint('typed facts the checks of `apq lint` ask, and the facts are stored, so a lint\n');
		CliIo.sysPrint('of the unchanged tree compiles neither. A configuration whose facts an earlier\n');
		CliIo.sysPrint('run stored for this very input is not compiled again: its verdict is the one\n');
		CliIo.sysPrint('that compile observed. One whose facts compile fails is typechecked plainly,\n');
		CliIo.sysPrint('so its verdict and errors are those of a run without the flag.\n');
		CliIo.sysPrint('The exception is a build whose one compile cannot answer for both, such as an\n');
		CliIo.sysPrint('hxml of several arms (`--next`): its facts are not stored, so it is compiled\n');
		CliIo.sysPrint('again for its verdict, on every --facts run and by a lint that asks the facts.\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Options:\n');
		CliIo.sysPrint('  --facts           Store the typed facts with the verdicts, from one compile\n');
		CliIo.sysPrint('  --forget-rejects  Drop the recorded fix rejections of this project first\n');
		CliIo.sysPrint('  -h, --help        Show this help\n');
	}

	/**
	 * The closing line of an `apq oracle` run: how many configurations typecheck, how many do not, and how many could not
	 * be asked. Exit 0 covers both "typechecks" and "could not run", so this line is what tells them apart — a caller
	 * that needs every configuration confirmed reads it (or the per-configuration lines), never the status alone.
	 */
	private static function verdictSummary(outcomes: Array<OracleOutcome>): String {
		final confirmed: Int = outcomes.filter(o -> o.match(Confirmed)).length;
		final rejected: Int = outcomes.filter(o -> o.match(Rejected(_))).length;
		final unavailable: Int = outcomes.length - confirmed - rejected;
		final tail: String = unavailable == 0 ? '' : ', $unavailable UNAVAILABLE (no verdict recorded for them)';
		return 'apq oracle: $confirmed of ${outcomes.length} configuration(s) typecheck, $rejected do NOT$tail\n';
	}

	/**
	 * The verdict of each configuration of `ready` from the compile that writes its typed facts, which stores them for the
	 * lint that follows. One that compile dropped is typechecked without the run's memo: the memo also recalls an earlier
	 * green of the same sources, which is no answer to a compile that has just failed.
	 */
	private static function typecheckStoringFacts(
		compiler: OracleProvider, ready: Array<OracleConfig>, grammar: GrammarPlugin
	): Array<OracleReading> {
		final remembered: Array<OracleConfig> = compiler.attachRun(ready, true, () -> [], grammar);
		final dropped: Array<{ name: String, reason: String }> = compiler.startFacts(remembered).finish()?.dropped ?? [];
		for (d in dropped) CliIo.stderr('apq oracle: ${d.name}: no compiler facts — ${d.reason}\n');
		final names: Array<String> = dropped.map(d -> d.name);
		final plain: Array<Bool> = ready.map(oracle -> names.contains(compiler.describeOracle(oracle)));
		function readings(of: Array<OracleConfig>, failed: Bool): Iterator<OracleReading> {
			final asked: Array<OracleConfig> = [ for (i => oracle in of) if (plain[i] == failed) oracle ];
			return compiler.typecheckEachReading(asked, false).iterator();
		}
		final again: Iterator<OracleReading> = readings(ready, true);
		final carried: Iterator<OracleReading> = readings(remembered, false);
		return plain.map(failed -> (failed ? again : carried).next());
	}

}
