package anyparse.query;

import anyparse.check.Check;
import anyparse.macro.EmbeddedSource;
import anyparse.query.CanonicalEdit.CarriedEdit;
import anyparse.query.ExitCode.*;
import anyparse.query.cli.BatchRun;
import anyparse.query.cli.CliCommand;
import anyparse.query.cli.CliContext;
import anyparse.query.cli.CliIo;
import anyparse.query.cli.CliRegistry;
import anyparse.query.cli.LanguageChoice;
import anyparse.query.cli.PostWriteFix;
import anyparse.query.cli.RetiredEnv;
import anyparse.query.cli.RunMatches;
import anyparse.query.cli.UsageFailure;
import anyparse.query.cli.WriteFailure;
import anyparse.query.cli.WriteJournal;
import anyparse.query.cli.WriteVerification;
import anyparse.query.cli.command.GateHookCommand;
import anyparse.query.cli.command.RegistryFollowCommand;
import anyparse.query.format.json.HaxelibJsonParser;
import anyparse.runtime.Span;

#if (sys || nodejs)
#end

/**
 * Recon cluster bucket: how many fixtures fall under a normalised
 * forward-locus key, a couple of example file paths, and one raw
 * locus sample for display. The cluster KEY is shared via the map
 * that owns the bucket; only the per-bucket payload lives here.
 *
 * `paths` holds the full path list (every file in the cluster) for
 * `apq recon --cluster <substr>` drill — distinct from `examples`,
 * which is capped at `RECON_EXAMPLES_PER_CLUSTER` for the histogram
 * "e.g. … in: A, B" display.
 */
typedef ReconCluster = {
	var count: Int;
	var examples: Array<String>;
	var paths: Array<String>;
	var rawSample: String;
};

/**
 * What ONE check answered for ONE file's share of its own findings, before the writer-emit gate
 * has had its say: the `findings` it was asked about, the `edits` it produced, whether an earlier
 * check this pass already claimed an overlapping region, and the sentence of whatever gate
 * refused those edits (null while nothing has).
 *
 * The group exists so a refusal can be attributed. `RefactorSupport.canonicalize` round-trips the
 * WHOLE spliced file, so its verdict is per FILE, and a flat edit array left the driver no way to
 * say which check's edits the writer would not write — or to keep the rest.
 */
typedef RuleEdits = {
	final rule: String;
	final findings: Array<Violation>;
	final edits: Array<{ span: Span, text: String }>;
	final carried: Array<CarriedEdit>;
	var overlapped: Bool;
	var refusal: Null<String>;
};

/**
 * What `apq fmt` decided, with the summary as DATA.
 *
 * `summary` is empty for every exit taken before a file was read (a usage
 * error, an empty match, a lang with no writer) — those already printed their
 * own sentence, and a count line about a run that never counted anything would
 * be the family's own defect.
 */
typedef FmtRunResult = { var exit: Int; var summary: String; };

/**
 * What ONE rule's autofix did over a whole `lint --fix` run — the ledger behind the per-rule
 * "reported but got no edit" block.
 *
 * `reported` is the FIRST pass's finding count (later passes see only what an earlier edit
 * exposed, so summing them would not be a number to compare `fixed N` against). `declined`
 * counts the first-pass findings that got no LANDED edit — either their `Check.fix`
 * answered with none at all, or it answered and the writer-emit gate refused the lot; the
 * measurement, taken where the call happens, that replaces guessing. `edits` accumulates over
 * EVERY pass on purpose: one edit anywhere PROVES the rule can fix, which is exactly the claim
 * a reader of `fixed 0` got wrong twice.
 *
 * `reasons` are the check's own `Violation.declineReason` texts — or, for an edit set the
 * writer-emit gate refused, that gate's sentence — each with the number of DECLINED findings that
 * carried it, never one sentence per rule. First-seen-wins was the shape while every
 * converted rule declined for a single cause; the first rule to adopt the field per-ARM declines for
 * four different ones on one tree (`unused-import`: 110 out-of-scope, 54 `#if`-guarded, 25 unknown
 * `using`, 15 unknown wildcard), and reporting whichever the file walk reached first would state one
 * quarter of the answer with the confidence of the whole. An empty array means the check said
 * nothing and the run must not invent it; a sum below `declined` means it spoke for only some.
 *
 * `refusals` counts the writer-emit gate's own refusals, per sentence, over EVERY pass, in EDIT SETS rather
 * than findings — the one thing `declined` cannot carry. `declined` is deliberately a FIRST-pass
 * measurement, because a later pass re-reports whatever an earlier edit exposed and summing those would
 * count one finding several times; but a gate refusal that first happens on pass 2 is no re-report, it is
 * the only word anyone gets about why that fix vanished, and it used to reach no report at all.
 *
 * `gateRefusalLines` renders it, in a block of its own under the ledger: an edit-set count and a
 * finding count are different quantities and one header cannot total both.
 *
 * `handedOff` / `handedOffReasons` are the share of `declined` / `reasons` that a `RiskyArm` rule's SAFE arm declined
 * only because its risky arm owns the finding (`riskyArmFindings` / `riskyCrossFileFindings`). They stay in the row
 * as declines while the risky phase never runs — the run then fixed nothing for those findings — and are taken back
 * out by `LintFixVerify.ledgerRiskyTallies` when it does run, because the arm's own tallies then answer for the very
 * same findings and counting both was counting each of them twice.
 */
typedef RuleFixOutcome = {
	var reported: Int;
	var declined: Int;
	var edits: Int;
	var reasons: Array<{ text: String, count: Int }>;
	var refusals: Array<{ text: String, count: Int }>;
	var handedOff: Int;
	var handedOffReasons: Array<{ text: String, count: Int }>;
};

/**
 * `apq` CLI entry point. Parses argv, picks a grammar plugin via
 * `--lang`, dispatches on the subcommand.
 *
 * Phase 1 surface: `apq ast <file> [--lang L] [--json] [--depth N]
 * [--select PATH] [--at LINE:COL] [--min-children N] [--max-children N]`.
 * Other subcommands (`search`,
 * `refs`, `meta`) are reserved — calling them prints a "deferred"
 * notice with the phase that owns each.
 */
@:nullSafety(Strict) final class Cli {

	public static function main(): Void {
		#if nodejs
		// A downstream reader that closes its end of the pipe early (piping into a
		// pager that only reads the first line) makes the NEXT write to
		// stdout/stderr fail with EPIPE — an 'error' event with no listener is an
		// uncaught exception on nodejs (a raw Node stack trace, no apq message,
		// seen at `FmtCommand.formatOneFile`). A well-behaved Unix CLI exits
		// quietly instead: the reader closing early is not a tool failure.
		// `process.exit` here is NOT the truncation hazard the `exitCode` comment
		// below warns about — that risk is for a normal completion still flushing
		// buffered output; here the write already failed unrecoverably, so there
		// is nothing left to flush, and letting the run continue would only
		// retrigger EPIPE on every subsequent write — one listener on the process
		// streams covers every long-output command (`fmt --list`, `lit`, `search`,
		// `show`, …), not just `fmt`.
		final proc: js.node.Process = js.Node.process;
		final epipeQuiet: (err: js.lib.Error) -> Void = (err: js.lib.Error) -> {
			if (Reflect.field(err, 'code') == 'EPIPE')
				proc.exit(0)
			else
				throw err;
		};
		proc.stdout.on(js.node.stream.Writable.WritableEvent.Error, epipeQuiet);
		proc.stderr.on(js.node.stream.Writable.WritableEvent.Error, epipeQuiet);
		// Set the exit code and let Node exit naturally — do NOT call
		// `Sys.exit` -> `process.exit`. `process.exit` terminates before async
		// `process.stdout`/`stderr` writes to a pipe fd flush, truncating
		// captured output at the ~8 KB pipe buffer (file / TTY fds write
		// synchronously, which is why `apq … > file` was always complete). `run`
		// is fully synchronous, so the event loop empties immediately and Node
		// drains stdout/stderr before exiting with this code.
		//
		// The command runs from a MICROTASK, not from the main script's own frame. V8 runs the
		// entry script under a VERBOSE `v8::TryCatch`, and under one EVERY throw builds a message
		// object (source location of the throw site, decoded from the optimized frame) even when a
		// JavaScript `catch` two frames up takes it. The generated parsers backtrack by throwing
		// `ParseError.backtrack` hundreds of thousands of times per run, so that bookkeeping was
		// a large share of all parsing. A microtask
		// runs under a non-verbose catcher, so the throw is a plain unwind. Same exit code, same
		// raw stack for a crash that escapes `run`.
		final args: Array<String> = Sys.args();
		js.Node.queueMicrotask(() -> proc.exitCode = entry(args));
		#elseif sys
		Sys.exit(run(Sys.args(), true));
		#else
		throw 'apq: only sys targets supported';
		#end
	}

	/**
	 * Pure-argv entry. Returns process exit code.
	 *
	 * The one place a `WriteFailure` becomes an exit code again. `writeFile` WAS reached from 31
	 * call sites in this class and from `FixVerifier`'s candidate writes, and only one of them —
	 * `formatOneFile` — caught anything: one unwritable file took the whole run down with a raw
	 * host error, no summary line, and part of the tree already rewritten. Catching at each site
	 * would be 31 catches that each have to decide what their op does next; catching here is the
	 * answer every one of them would have given — say which file, and exit non-zero.
	 *
	 * Only this exception. An internal error still reaches the reader as a stack trace, which is
	 * what a bug wants.
	 *
	 * `runLedger` is the run's warn-once ledger when the caller wants to read what the run said afterwards;
	 * omitted, the run owns a fresh one.
	 */
	public static function run(args: Array<String>, chooseLanguage: Bool = false, ?runLedger: RunLedger): Int {
		final ledger: RunLedger = runLedger ?? new RunLedger();
		try {
			return dispatch(args, chooseLanguage, ledger);
		} catch (exception: WriteFailure) {
			// Named with the subcommand, like every other line the CLI prints: a bare `apq:` costs
			// a script the identity of the op that failed, and `args[0]` is the op by construction
			// (the empty / `--help` argv returned above).
			CliIo.stderr('apq ${args[0]}: ${exception.message}\n');
			return EXIT_RUNTIME;
		} catch (exception: ConfigConflict) {
			// The project's own config files disagree: a fact about the tree, not a bug.
			CliIo.stderr('apq ${args[0]}: ${exception.message}\n');
			return EXIT_RUNTIME;
		} catch (exception: UsageFailure) {
			// A bad flag (missing value, unparseable `--limit`, unknown `--lang`) is a fact about
			// the argv, not a bug — same shape as the WriteFailure catch above, EXIT_USAGE instead
			// of EXIT_RUNTIME. Everything else (a plain String / Dynamic throw, a real exception)
			// still reaches `main` as a raw stack — what an internal bug wants.
			CliIo.stderr('apq ${args[0]}: ${exception.message}\n');
			return EXIT_USAGE;
		}
	}

	/**
	 * The process entry's dispatch: `apq --batch` runs the calls it names, `apq --version` prints `version`, any other argv is
	 * one command; a retired `HXQ_` name the engine reads, still set, stops the process before any (`RetiredEnv`).
	 */
	public static function entry(args: Array<String>): Int {
		final retired: Null<String> = RetiredEnv.refusal(RetiredEnv.ENGINE, Sys.getEnv);
		if (retired != null) {
			CliIo.stderr('apq: $retired\n');
			return EXIT_USAGE;
		}
		if (args[0] == BatchRun.FLAG) return BatchRun.main(args);
		if (args[0] != '--version') return run(args, true);
		CliIo.sysPrint('${version()}\n');
		return EXIT_OK;
	}

	/** The version `apq --version` prints: the one of the `haxelib.json` this engine was compiled beside. */
	public static function version(): String {
		return HaxelibJsonParser.parse(EmbeddedSource.ownText('haxelib.json')).version ?? 'unknown';
	}

	/**
	 * The subcommand switch — every op's entry, and the whole of what `run` wraps.
	 *
	 * Separate from `run` so the write-failure catch has somewhere to sit that is not inside 100
	 * arms: the split is the catch, and nothing else moved.
	 */
	private static function dispatch(args: Array<String>, chooseLanguage: Bool, ledger: RunLedger): Int {
		if (args.length == 0 || args[0] == '-h' || args[0] == '--help') {
			printUsage();
			return EXIT_OK;
		}
		final cmd: String = args[0];
		final registered: Null<CliCommand> = CliRegistry.find(cmd);
		if (registered == null) {
			// The nearest real names, NOT the whole help page: `printUsage()` here answered one mistyped
			// word with the whole help page, the largest thing this CLI printed for a reader who needed a
			// name. `CliRegistry` owns the wording and the near-miss ranking; the second line names the
			// full list.
			for (line in CliRegistry.unknownCommandLines(cmd)) CliIo.stderr(line);
			return EXIT_USAGE;
		}
		if (registered is GateHookCommand) return registered.run(args.slice(1), new CliContext(false, ledger));
		// `--fix` is stripped ONLY for a command that declares `PostWriteFix`. `lint` owns a
		// `--fix` of its own, over the whole scope and with its own fixed-point passes, and an
		// unconditional strip here would swallow it — so the marker is what makes this legal,
		// not the spelling of the flag. Resolving the command first is what allows the test.
		final takesFix: Bool = registered is PostWriteFix;
		// A command that writes source declares `--write`; what it writes is typechecked once it returns (`WriteVerification`).
		// `--verify` is left in the argv of a command that reads one of its own (`fmt`, `move`), and asks for the check too.
		final writes: Bool = registered.flags().declares('--write');
		final ownVerify: Bool = registered.flags().declares(WriteVerification.OPT_IN);
		var requireMatch: Bool = false;
		var postWriteFix: Bool = false;
		var verify: Bool = writes;
		var forced: Bool = false;
		final rest: Array<String> = [];
		for (a in RegistryFollowCommand.withoutOptOut(args.slice(1), takesFix, ledger))
			if (a == '--exit-on-empty' || a == '--require-match') {
				requireMatch = true;
			} else if (takesFix && a == '--fix') {
				postWriteFix = true;
			} else if (writes && a == WriteVerification.OPT_OUT) {
				verify = false;
			} else if (writes && a == WriteVerification.OPT_IN) {
				forced = true;
				if (ownVerify) rest.push(a);
			} else {
				rest.push(a);
			}
		final unknown: Null<String> = registered.flags().unknownFlag(rest);
		if (unknown != null) throw new UsageFailure('unknown option "$unknown" — `apq $cmd --help` lists its options');
		// The process entry names no default grammar: an argv with no `--lang` runs once per grammar its files, its stdin
		// or its project config name (`LanguageChoice`), and exits with the worst status of the runs; nothing named is a
		// usage error. An in-process caller keeps its argv as given.
		// re-bound because strict null-safety does not carry the narrowed `registered` into a closure
		final command: CliCommand = registered;
		final run: () -> Int = if (chooseLanguage) {
			final chosen: LanguageChoiceResult = LanguageChoice.choose(rest, command, CliIo.readStdin);
			runEach.bind(command, chosen, requireMatch, postWriteFix, ledger);
		} else {
			() -> command.run(rest, new CliContext(requireMatch, ledger, postWriteFix));
		};
		if (!verify) return run();
		final journal: WriteJournal = new WriteJournal();
		return WriteVerification.settle(cmd, journal, WriteJournal.during(journal, run), forced, ledger);
	}

	private static function printUsage(): Void {
		CliIo.sysPrint('apq — anyparse query CLI\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Usage: apq <command> [options] <file>\n');
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Commands:\n');
		for (command in CliRegistry.commands()) CliIo.sysPrint(CliRegistry.helpLine(command.name()));
		CliIo.sysPrint('\n');
		CliIo.sysPrint('Global options:\n');
		CliIo.sysPrint('  --lang <name>   Pick grammar plugin (default: the one the file extensions, or stdin, name)\n');
		CliIo.sysPrint('  -h, --help      Show help\n');
		CliIo.sysPrint('  --version       Print the version\n');
		CliIo.sysPrint(
			'  --verify        A --write that only edits files is typechecked too (one that creates or deletes one always is)\n'
		);
		CliIo.sysPrint('  --no-verify     A --write is never typechecked\n');
	}

	/**
	 * `command` run once per argv `chosen` holds, each with a context of its own; the worst (highest) status of the runs.
	 * Over several runs `--exit-on-empty` judges the call: it fails only when every run's find-walk came back empty.
	 */
	private static function runEach(
		command: CliCommand, chosen: LanguageChoiceResult, requireMatch: Bool, postWriteFix: Bool, ledger: RunLedger
	): Int {
		if (chosen.runs.length == 1) return command.run(chosen.runs[0], new CliContext(requireMatch, ledger, postWriteFix, chosen.stdin));
		final matches: RunMatches = new RunMatches();
		var worst: Int = EXIT_OK;
		for (i => argv in chosen.runs) {
			// Each of several runs leads with `--lang <name>` (`LanguageChoice.perLanguage`): the label says whose grammar the
			// hits and the summary that follow on this run belong to.
			CliIo.stderr('apq ${command.name()}: --lang ${argv[1]} (run ${i + 1} of ${chosen.runs.length})\n');
			final code: Int = command.run(argv, new CliContext(false, ledger, postWriteFix, chosen.stdin, matches));
			if (code > worst) worst = code;
		}
		return requireMatch && worst == EXIT_OK && matches.allEmpty() ? EXIT_RUNTIME : worst;
	}

}
