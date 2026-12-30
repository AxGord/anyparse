package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.core.PhaseTimings;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.query.CondRegionLiveness;
import anyparse.query.FileIdentity;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.OracleProvider.CompiledSet;
import anyparse.query.OracleProvider.ConfigCoverage;
import anyparse.query.OracleProvider.OracleCoverageMemo;
import anyparse.query.OracleProvider.OracleExclusion;
import anyparse.query.OracleProvider.UsableCoverage;
import haxe.io.Path;
import sys.FileSystem;

using anyparse.util.Groups;

/**
 * One arm of the probed compile: the source files that arm READ, and the define names it
 * ran under.
 *
 * An hxml is a sequence of `--next` arms and each one is its own compilation — its own
 * defines, its own set of modules. A region is typechecked when SOME arm both reads its
 * file and makes it live, so the two facts have to travel together: a union of every
 * arm's defines would prove `#if (a && b)` live for an `a` from one arm and a `b` from
 * another, which no compile ever did.
 *
 * `defines` carries NAMES only, `key=value` reduced to `key`. Positive-only: a name here
 * IS defined for that arm, a name absent from it is UNKNOWN rather than undefined — the
 * compiler prints its `Defines:` line before init macros run, and this list is that line
 * plus the `--macro define(...)` calls the same transcript goes on to report.
 */
typedef CompiledArm = {

	var files: Array<String>;
	var defines: Array<String>;

	/**
	 * The roots the arm's compile resolves a module under, from the compiler's own `Classpath:` line — empty
	 * when the transcript named none, which is an UNKNOWN reach rather than a build that sees nothing.
	 */
	var classPaths: Array<String>;

}

/**
 * WHICH FILES and WHICH REGIONS of them the configured compiler oracle actually
 * compiles — the question a `RiskyFix` verdict depends on.
 *
 * `FixVerifier` proves a risky edit safe by writing it and running
 * `haxe <hxml> --no-output`: exit 0 keeps the edit, non-zero reverts it. That proof
 * is only worth anything for code the compiler TYPECHECKED. An hxml routinely compiles a
 * SUBSET of the tree a lint run walks — a `--macro include(pkg, true, [ignored…])`
 * list, a `-main` that reaches part of the sources, per-target arms that exclude
 * whole packages. For anything outside that subset the typecheck cannot fail no matter
 * what the edit did, so a green oracle proves exactly nothing, and reporting it as
 * `risky-fix verified` is a claim about a control that could not have fired: a
 * deliberate `var x:Int = "not an int"` in a file the hxml does not reach leaves the
 * oracle at exit 0, the same edit in a reached file fails it.
 *
 * The same hole exists one level down, INSIDE a compiled file: a `#if` branch the arm's
 * defines exclude is skipped at lex time, so the file still earns its `Parsed` line while
 * that branch is typechecked by nothing. `covers` answers TRUE for both, which is why
 * `uncovered` — the answer a caller should be asking — takes the edit's own offsets and
 * hands the region half to `CondRegionLiveness`.
 *
 * ## How the set is determined
 *
 * By ASKING THE COMPILER, not by modelling the hxml. `haxe -v` prints one
 * `Parsed <path>` line per source file it reads, a `Defines:` line opening each arm, and
 * a `Calling macro haxe.macro.Compiler.define (--macro define('x'))` line for an init
 * macro that adds one after that. `--each` pushes the flags in front of it into EVERY
 * `--next` arm; without it only one arm answers, and which arm depends on where the flag
 * sits, not on what the oracle compiles. So one `haxe -v --each <hxml> --no-output` from
 * the oracle's own directory names the whole compiled set, across arms, through include
 * chains, through `--macro include(…)` ignore lists, and through any other hxml mechanism
 * this class would otherwise have to model.
 *
 * `--no-output` sits AFTER the hxml on purpose — see `probe`.
 *
 * Cost is one compile — `-v` is a print flag, not extra work — and the probe pays for
 * itself the moment one uncovered file is declined, because that file's own full
 * typecheck is then never spawned.
 *
 * ## The answer is THREE-valued
 *
 * `covers` / `uncovered` say yes or no, and `known` says whether it may be believed at
 * all. A probe that could not run (no `haxe`, a non-zero status, output with no `Parsed`
 * line, a target with no filesystem) yields an UNKNOWN coverage, and unknown coverage
 * is not coverage: `covers` answers false for every file, so a caller that reads it
 * as permission is refused rather than misled. An oracle whose compiled set cannot be
 * established is, for the purposes of a safety gate, no oracle at all — which is
 * exactly how a project with no `compilerOracle` key is already treated.
 *
 * The region half is three-valued for its own reason, spelled out in
 * `CondRegionLiveness`: the define list is POSITIVE-ONLY, so an unlisted flag is unknown
 * rather than undefined, and every unknown costs a decline instead of a permission.
 *
 * ## What it does NOT establish — the residual holes, plainly
 *
 * - **A define this cannot SEE costs a decline, and there are two kinds.** An arm's
 *   define list is the compiler's `Defines:` line plus the `--macro define(...)` calls
 *   the same transcript reports. A define set from inside a BUILD macro appears in
 *   neither, and a condition comparing a define's VALUE (`haxe_ver >= 4.0`) has nothing
 *   to compare against. Both leave the region unknown and the edit report-only. Never
 *   the other way round: absence is never read as "not defined".
 * - **The set is a SNAPSHOT, in both halves.** `FixVerifier` probes once per run; a fix
 *   that removes the last reference to a module can drop it out of the compiled set
 *   afterwards, and one that changes which arm compiles a file is outside what a single
 *   probe can describe.
 * - **`size` counts every source the compile reads**, standard library and haxelibs
 *   included. It is a scale, not a project file count.
 */
@:nullSafety(Strict) final class OracleCoverage implements CompiledSet {

	/**
	 * Spawn buffer for the probe, in bytes. Node's default is 1 MiB and a real project
	 * blows straight through it — 815 KB of `-v` output for Pony's two arms, 2.1 MB for
	 * this project's own `test-js.hxml`. What an overflow costs is the WHOLE risky phase,
	 * not a wrong decline: node reports it as a spawn error with a null status and a
	 * truncated stdout, which `probe` reads as an UNKNOWN compiled set.
	 */
	private static inline final PROBE_BUFFER: Int = 256 * 1024 * 1024;

	/** The extension of a source file the compiler parses. */
	private static final SOURCE_EXTENSION: String = 'hx';

	/** The `haxe -v` line prefix that names a source file the compiler read. */
	private static final PARSED_PREFIX: String = 'Parsed ';

	/** The `haxe -v` line that OPENS one compile arm and names the defines it starts with. */
	private static final DEFINES_PREFIX: String = 'Defines:';

	/** The `haxe -v` line naming the roots one compile arm resolves modules under, printed before that arm's `Defines:`. */
	private static final CLASSPATH_PREFIX: String = 'Classpath:';

	/**
	 * The `haxe -v` line shape of an init macro that ADDS a define after the `Defines:`
	 * line was printed — `Calling macro haxe.macro.Compiler.define (--macro
	 * define('nodejs'):1)`.
	 *
	 * Without it the define set is not merely incomplete, it misses the one that matters
	 * most: hxnodejs declares `nodejs` from its `extraParams.hxml` exactly this way, so on
	 * this project every `#if nodejs` region — which is most of the process-touching code —
	 * would be unprovable and every risky fix in one declined. A `Compiler.define` called
	 * from INSIDE a build macro prints its call site rather than its argument and stays
	 * invisible, which costs a decline and never a wrong permission.
	 */
	private static final MACRO_DEFINE_PREFIX: String = 'Calling macro haxe.macro.Compiler.define (--macro define(';

	/** The one sentence every target-without-a-process arm of this class answers with. */
	private static final UNSUPPORTED_TARGET: String = 'compiler oracle coverage requires a sys or nodejs target';

	/**
	 * How many source files the oracle's compile READS — standard library and haxelibs
	 * included, so it is a scale rather than a project file count. 0 when the set is unknown.
	 */
	public var size(get, never): Int;

	/** Whether the compiled set could be established at all — false makes every `covers` answer false. */
	public var known(get, never): Bool;

	/** Why the compiled set is unknown; empty when it is known. */
	public final reason: String;

	/**
	 * Absolute, symlink-resolved paths of every source file the oracle's compile read, or
	 * null when the probe could not answer — the two states `known` distinguishes.
	 */
	private final _compiled: Null<Array<String>>;

	/**
	 * The compile ARMS behind that union — see `CompiledArm`. Empty when the set is
	 * unknown, and empty is the answer that proves no region live.
	 */
	private final _arms: Array<CompiledArm>;

	private function new(compiled: Null<Array<String>>, arms: Array<CompiledArm>, reason: String) {
		_compiled = compiled;
		_arms = arms;
		this.reason = reason;
	}

	private inline function get_known(): Bool {
		return _compiled != null;
	}

	private function get_size(): Int {
		final paths: Null<Array<String>> = _compiled;
		return paths == null ? 0 : paths.length;
	}

	/** `CompiledSet`: whether the compile read no file of `module` and none outside `dirs`. */
	public function readsNo(module: String, dirs: Array<String>): Bool {
		#if (sys || nodejs)
		final paths: Null<Array<String>> = _compiled;
		final cwd: String = Sys.getCwd();
		final prefixes: Array<String> = dirs.map(dir -> directoryPrefix(FileIdentity.canonical(cwd, dir)));
		final file: String = '/${module.replace('.', '/')}.';
		return paths != null && paths.foreach(path -> !path.contains(file) && prefixes.exists(prefix -> path.startsWith(prefix)));
		#else
		return false;
		#end
	}

	/**
	 * Does the oracle's compile READ `file`? False for a file outside the compiled set AND
	 * for every file when the set is unknown — the caller must not be able to turn a
	 * missing answer into a permission.
	 */
	public function covers(file: String): Bool {
		#if (sys || nodejs)
		final paths: Null<Array<String>> = _compiled;
		return paths != null && paths.contains(FileIdentity.canonical(Sys.getCwd(), file));
		#else
		return false;
		#end
	}

	/**
	 * Why an edit set covering `spans` in `file` is NOT verifiable by the oracle's
	 * compile — a sentence ready to quote in a decline — or null when it is.
	 *
	 * Two ways it can fail, and they are different facts. The FILE may sit outside the
	 * compiled set, which is what `covers` answers. Or the file may be compiled while the
	 * REGION the edit lands in is not: a `#if` branch the arm's defines exclude is skipped
	 * at lex time, so the file still earns its `Parsed` line and a typecheck after the edit
	 * cannot fail whatever the edit did (a planted `final _planted: Int = 'not an int';` in a
	 * branch the oracle's defines exclude leaves it at exit 0; the same line in the compiled
	 * branch fails with `String should be Int`).
	 *
	 * An arm must satisfy BOTH halves at once — read this file AND make every byte of every span live —
	 * because a region is only ever typechecked by a compile that did both.
	 */
	public function uncovered(file: String, source: String, spans: Array<Span>, shape: RefShape, regions: Array<LexRegion>): Null<String> {
		#if (sys || nodejs)
		final paths: Null<Array<String>> = _compiled;
		if (paths == null) return reason;
		final key: String = FileIdentity.canonical(Sys.getCwd(), file);
		if (!paths.contains(key)) return fileGap(paths.length);
		var regionGap: Null<String> = null;
		var claimed: Bool = false;
		for (arm in _arms) if (arm.files.contains(key)) {
			claimed = true;
			final gap: Null<String> = CondRegionLiveness.unproven(source, shape, spans, arm.defines, regions);
			if (gap == null) return null;
			if (regionGap == null) regionGap = gap;
		}
		final gap: Null<String> = regionGap;
		// The union holds the file but no ARM claims it, so the transcript could not be read
		// apart. Saying the oracle does not compile the file would be false; this state is its
		// own, and it is unreachable while `probe` builds the union out of the arms.
		return if (!claimed)
			'the compiler oracle\'s compile arms could not be told apart for this file'
		else if (gap == null)
			fileGap(paths.length)
		else
			'the compiler oracle does not typecheck this region ($gap is live under no compiled arm)';
		#else
		return UNSUPPORTED_TARGET;
		#end
	}

	/**
	 * Why a compile that reads `file` cannot resolve one of `modules` (dotted import paths) — a sentence ready to quote in a
	 * decline — or null when every arm that reads it can, or when the answer is unknown.
	 *
	 * An arm resolves a module only under its own `Classpath:` roots, and a build is a failed build the moment ONE arm
	 * reading the file lacks a module the file now imports. An arm whose roots the transcript did not name proves nothing
	 * either way, and an unknown or unclaimed file has no arm to ask: both answer null, since a refusal here is a decline of
	 * a fix and the typecheck net still stands behind it.
	 */
	public function unreached(file: String, modules: Array<String>): Null<String> {
		#if (sys || nodejs)
		if (_compiled == null) return null;
		final key: String = FileIdentity.canonical(Sys.getCwd(), file);
		for (arm in _arms)
			if (arm.classPaths.length != 0 && arm.files.contains(key))
				for (module in modules)
					if (!holdsModule(arm.classPaths, module))
						return 'the build that compiles this file cannot see `$module` (its classpath does not hold it)';
		#end
		return null;
	}

	/**
	 * The compiled set of `hxml` as run from `cwd` under `defines`, established by one
	 * `haxe -v <-D …> --each <hxml> --no-output` spawn. Every condition the probe cannot answer
	 * under returns an UNKNOWN coverage carrying its own diagnostic, never an empty set
	 * pretending to be an answer.
	 *
	 * The `defines` belong IN the probe: they are part of the configuration that will judge the
	 * edit, so a probe without them describes a different compile — a different compiled set and,
	 * one level down, a different set of live `#if` branches. They need no separate plumbing into
	 * the arms, because the compiler's own `Defines:` line reports them.
	 *
	 * The flag ORDER is the whole fidelity of the claim. `--each` pushes what precedes it
	 * into every `--next` arm, so `-v --no-output --each <hxml>` would suppress output in
	 * ARMS THE ORACLE LETS EMIT: the oracle's own `haxe <hxml> --no-output` appends the
	 * flag, which joins the LAST arm only. The probe has to run the compile it is
	 * describing — an arm consuming an earlier arm's output would otherwise fail the probe
	 * while passing the oracle, and the whole risky phase would decline on a difference the
	 * probe invented. A `-D` sits ahead of `--each` for the same reason, and
	 * `CompilerOracle.oracleArgs` is where the typecheck spells the identical discipline.
	 */
	public static function probe(hxml: String, cwd: Null<String>, ?defines: Array<String>): OracleCoverage {
		#if (sys || nodejs)
		final root: String = cwd ?? Sys.getCwd();
		return fromRun(root, hxml, probeOutput(root, probeArgs(hxml, defines ?? [])));
		#else
		return unknown(UNSUPPORTED_TARGET);
		#end
	}

	/**
	 * `probe` for every configuration of `oracles`, the compiles overlapping (`ProcessSpawn.runAll`, bounded by
	 * `ProcessSpawn.parallelism`) — each `-v` compile writes nothing, so they share nothing but the machine. One coverage
	 * per configuration in the same order; a configuration marked `unavailable` is an unknown coverage carrying that
	 * reason, with no spawn. On a target whose spawn cannot honour a directory the probes run one by one through
	 * `probe`, which refuses there on its own.
	 */
	public static function probeAll(oracles: Array<OracleConfig>): Array<OracleCoverage> {
		#if (sys || nodejs)
		if (!ProcessSpawn.honoursCwd())
			return oracles.map(
				oracle -> oracle.unavailable == null ? probe(oracle.hxml, oracle.dir, oracle.defines) : unknown(oracle.unavailable ?? '')
			);
		final asked: Array<OracleConfig> = [ for (oracle in oracles) if (oracle.unavailable == null) oracle ];
		final runs: Array<ProcessRun> = remembered(asked);
		var next: Int = 0;
		return [ for (oracle in oracles) {
			final unavailable: Null<String> = oracle.unavailable;
			unavailable == null ? fromRun(oracle.dir ?? Sys.getCwd(), oracle.hxml, reworded(runs[next++])) : unknown(unavailable);
		} ];
		#else
		return [ for (_ in oracles) unknown(UNSUPPORTED_TARGET) ];
		#end
	}

	/**
	 * The probes for `oracles`, one per configuration in the same order, each taken ONCE: `memo`
	 * holds every probe after the first call, and a caller handed a previous phase's probes seeds it
	 * with those.
	 *
	 * Reused BY CONFIGURATION, never by position: a later phase judges its own subset of the
	 * configurations (a build can turn red or unrunnable in between), and a probe handed to the wrong
	 * configuration answers coverage for a compile that will not be the one judging — an edit only an
	 * excluded build reads would pass the gate and be "verified" by builds that never read it. A
	 * configuration with no probe in the memo is probed now.
	 *
	 * LAZY because a probe is a whole compile per configuration and a run whose checks propose
	 * nothing must pay for none; shared because both verified `--fix` phases memoise.
	 */
	public static function probedOnce(memo: OracleCoverageMemo, oracles: Array<OracleConfig>): Array<CompiledSet> {
		// every configuration the memo lacks is probed in ONE overlapping batch, each distinct one once
		final missing: Array<OracleConfig> = [];
		for (oracle in oracles) if (!memo.probes.exists(p -> sameConfig(p.config, oracle)) && !missing.exists(m -> sameConfig(m, oracle)))
			missing.push(oracle);
		final probed: Array<OracleCoverage> = probeAll(missing);
		for (i in 0...missing.length) memo.probes.push({ config: missing[i], coverage: probed[i] });
		return oracles.map(probedFor.bind(memo));
	}

	/**
	 * `usable` over the probes for `oracles`, settled ONCE per memo: the first call probes, splits,
	 * and appends the split's exclusions to `excluded`; every later call answers the same split and
	 * appends nothing, so a phase names each exclusion once however many candidates ask.
	 */
	public static function usableOnce(
		memo: OracleCoverageMemo, oracles: Array<OracleConfig>, excluded: Array<OracleExclusion>
	): UsableCoverage {
		final held: Null<UsableCoverage> = memo.usable;
		if (held != null) return held;
		final fresh: UsableCoverage = usable(oracles, probedOnce(memo, oracles));
		for (exclusion in fresh.excluded) excluded.push(exclusion);
		memo.usable = fresh;
		return fresh;
	}

	/**
	 * Split `oracles` (paired by position with their `coverages`) into the configurations whose
	 * compiled set is known and the ones that cannot say what they compile, each of the latter named
	 * with a sentence saying why.
	 *
	 * An unknown-coverage configuration cannot make an edit VERIFIABLE — nothing it says proves it
	 * reads the edited code — but its baseline is green, so a rejection from it is attributable: it
	 * may compile that code, and it keeps its VETO (`unknown`, which every verification asks along
	 * with the covering configurations). The phase stops only when no configuration's set is known
	 * (`stop`), since then no edit can be shown verifiable at all.
	 */
	public static function usable(oracles: Array<OracleConfig>, coverages: Array<CompiledSet>): UsableCoverage {
		final configs: Array<OracleConfig> = [];
		final known: Array<CompiledSet> = [];
		final unknown: Array<OracleConfig> = [];
		final excluded: Array<OracleExclusion> = [];
		var first: Null<String> = null;
		for (i in 0...oracles.length) {
			final coverage: CompiledSet = coverages[i];
			if (coverage.known) {
				configs.push(oracles[i]);
				known.push(coverage);
				continue;
			}
			if (first == null) first = coverage.reason;
			unknown.push(oracles[i]);
			excluded.push({
				config: oracles[i],
				cause: Coverage,
				sentence: '${OracleDeclaration.describeOracle(oracles[i])} cannot vouch for any edit — its compiled set is unknown'
				+ ' (${coverage.reason}); it still typechecks every candidate, so it can refuse one'
			});
		}
		return {
			configs: configs,
			coverages: known,
			unknown: unknown,
			excluded: excluded,
			stop: configs.length == 0 ? first : null
		};
	}

	/** A coverage that declines to answer, carrying `reason` — the shape every failed probe returns. */
	public static function unknown(reason: String): OracleCoverage {
		return new OracleCoverage(null, [], reason);
	}

	/**
	 * A coverage over an explicit file list, each path resolved against `root`, read as ONE
	 * arm running under `defines`. The seam a test drives the gate through without a
	 * compiler, and the one place the probe's own output shape and the membership test meet.
	 *
	 * `defines` defaults to EMPTY, which proves no conditional region live — so a fixture
	 * that says nothing about defines gets the conservative answer rather than an
	 * accidental permission.
	 */
	public static function of(paths: Array<String>, root: String, ?defines: Array<String>, ?classPaths: Array<String>): OracleCoverage {
		#if (sys || nodejs)
		final resolved: Array<String> = paths.map(path -> FileIdentity.canonical(root, path));
		return new OracleCoverage(resolved, [{
			files: resolved,
			defines: defines ?? [],
			classPaths: (classPaths ?? []).map(path -> FileIdentity.canonical(root, path))
		}], '');
		#else
		return unknown(UNSUPPORTED_TARGET);
		#end
	}

	/**
	 * The path token of every `Parsed <path>` line in one `haxe -v` transcript, deduped,
	 * in first-appearance order. Pure — the compiler parses a module once per compilation
	 * context and again for the macro context, so the raw lines repeat.
	 */
	public static function parsedPaths(verboseOutput: String): Array<String> {
		final paths: Array<String> = [];
		for (rawLine in verboseOutput.split('\n')) {
			final line: String = rawLine.trim();
			if (!line.startsWith(PARSED_PREFIX)) continue;
			// Non-empty by construction: the line is already trimmed and starts with the
			// prefix's trailing space, so what follows cannot be blank.
			final path: String = line.substr(PARSED_PREFIX.length);
			paths.pushUnique(path);
		}
		return paths;
	}

	/**
	 * The ARMS of one `haxe -v` transcript, in order: for each `Defines:` line, the source
	 * files parsed after it and the defines it declares — the line's own `;`-separated
	 * names plus every `--macro define(...)` the arm goes on to report. Pure.
	 *
	 * `Defines:` is what opens an arm because the compiler prints it before it parses
	 * anything, so every `Parsed` line and every init-macro line that follows belongs to
	 * the arm it opened. A `Parsed` line before any `Defines:` line — which no compiler
	 * version observed here produces — opens an arm with an EMPTY define set, so the file
	 * still counts as compiled while none of its conditional regions is provable.
	 */
	public static function parseArms(verboseOutput: String): Array<CompiledArm> {
		final arms: Array<CompiledArm> = [];
		var pendingRoots: Array<String> = [];
		for (rawLine in verboseOutput.split('\n')) {
			final line: String = rawLine.trim();
			if (line.startsWith(CLASSPATH_PREFIX)) {
				pendingRoots = classPathsOf(line);
				continue;
			}
			if (line.startsWith(DEFINES_PREFIX)) {
				arms.push({ files: [], defines: definesOf(line), classPaths: pendingRoots });
				pendingRoots = [];
				continue;
			}
			final parsed: Bool = line.startsWith(PARSED_PREFIX);
			if (!parsed && !line.startsWith(MACRO_DEFINE_PREFIX)) continue;
			if (arms.length == 0) arms.push({ files: [], defines: [], classPaths: [] });
			final arm: CompiledArm = arms[arms.length - 1];
			if (parsed) {
				final path: String = line.substr(PARSED_PREFIX.length);
				if (!arm.files.contains(path)) arm.files.push(path);
				continue;
			}
			final name: Null<String> = macroDefineName(line);
			if (name != null && !arm.defines.contains(name)) arm.defines.push(name);
		}
		return arms;
	}

	/** The define NAMES of one `Defines:` line, `key=value` reduced to `key`. Pure. */
	public static function definesOf(definesLine: String): Array<String> {
		final names: Array<String> = [];
		for (entry in definesLine.substr(DEFINES_PREFIX.length).split(';')) {
			final token: String = entry.trim();
			if (token == '') continue;
			final equals: Int = token.indexOf('=');
			final name: String = equals < 0 ? token : token.substr(0, equals);
			if (name != '' && !names.contains(name)) names.push(name);
		}
		return names;
	}

	/**
	 * The define a `Calling macro haxe.macro.Compiler.define (--macro define('x'):1)` line
	 * names — the FIRST quoted argument, since `define('KEY', 'value')` names the key
	 * first — or null when the line carries no quoted argument at all. Pure.
	 */
	public static function macroDefineName(line: String): Null<String> {
		final open: Int = line.indexOf('\'', MACRO_DEFINE_PREFIX.length);
		final openDouble: Int = line.indexOf('"', MACRO_DEFINE_PREFIX.length);
		final quoteAt: Int = open < 0 || (openDouble >= 0 && openDouble < open) ? openDouble : open;
		if (quoteAt < 0) return null;
		final close: Int = line.indexOf(line.charAt(quoteAt), quoteAt + 1);
		return close <= quoteAt + 1 ? null : line.substring(quoteAt + 1, close);
	}

	/** The `-v` probe's argument vector for `hxml` under `defines` — see `probe` for why the order is what it is. */
	public static function probeArgs(hxml: String, defines: Array<String>): Array<String> {
		return ['-v'].concat(CompilerOracle.defineFlags(defines)).concat(['--each', hxml, '--no-output']);
	}

	/** Whether `file` is a source the compiler parses — what a `Parsed` line can name. */
	public static function isSource(file: String): Bool {
		return Path.extension(file) == SOURCE_EXTENSION;
	}

	/**
	 * The module a build names `file` by: its path under the first of `classPaths` that holds it, dot-separated, extension
	 * dropped. Null when no root holds it, it is no source, or a segment is not a legal package or type name — an `import.hx`
	 * among them, which no command line may name.
	 */
	public static function moduleUnder(classPaths: Array<String>, file: String): Null<String> {
		#if (sys || nodejs)
		if (!isSource(file)) return null;
		final key: String = FileIdentity.canonical(Sys.getCwd(), file);
		for (root in classPaths) {
			final dir: String = FileIdentity.canonical(Sys.getCwd(), root);
			final prefix: String = dir.endsWith('/') ? dir : '$dir/';
			if (!key.startsWith(prefix)) continue;
			final segments: Array<String> = Path.withoutExtension(key.substr(prefix.length)).split('/');
			final type: String = segments.pop() ?? '';
			final legal: Bool = ~/^[A-Z][A-Za-z0-9_]*$/.match(type) && segments.foreach(s -> ~/^[a-z_][A-Za-z0-9_]*$/.match(s));
			return legal ? segments.concat([type]).join('.') : null;
		}
		#end
		return null;
	}

	/**
	 * Whether a build with `classPaths` (absolute roots) resolves the import path `module`: some root holds the file of its
	 * longest module prefix, because `pack.Module.member` and `pack.Module.Sub` both import through `pack/Module.hx`.
	 */
	public static function holdsModule(classPaths: Array<String>, module: String): Bool {
		#if (sys || nodejs)
		final segments: Array<String> = module.split('.');
		var length: Int = segments.length;
		while (length > 0) {
			final relative: String = segments.slice(0, length).join('/') + '.$SOURCE_EXTENSION';
			for (root in classPaths) if (FileSystem.exists(Path.join([root, relative]))) return true;
			length--;
		}
		#end
		return false;
	}

	/** The roots of one `Classpath:` line, the compiler's implicit current directory (an empty entry) read as `.`. Pure. */
	public static function classPathsOf(classpathLine: String): Array<String> {
		return classpathLine.substr(CLASSPATH_PREFIX.length).split(';').map(entry -> entry.trim() == '' ? '.' : entry.trim());
	}

	/** The coverage one probe spawn of `hxml`, run from `root`, reports. */
	private static function fromRun(root: String, hxml: String, result: ProcessRun): OracleCoverage {
		#if (sys || nodejs)
		if (result.failure != '') return unknown(result.failure);
		final status: Null<Int> = result.status;
		if (status == null) return unknown('the coverage probe produced no exit status');
		if (status != 0) return unknown('`haxe -v --each $hxml --no-output` exited $status');
		final tokens: Array<String> = parsedPaths(result.out);
		if (tokens.length == 0) return unknown('`haxe -v` named no parsed source file');
		final arms: Array<CompiledArm> = [
			for (arm in parseArms(result.out)) {
				files: [ for (token in arm.files) FileIdentity.canonical(root, token) ],
				defines: arm.defines,
				classPaths: [ for (token in arm.classPaths) FileIdentity.canonical(root, token) ]
			}
		];
		return new OracleCoverage(tokens.map(token -> FileIdentity.canonical(root, token)), arms, '');
		#else
		return unknown(UNSUPPORTED_TARGET);
		#end
	}

	/**
	 * The `-v` probe runs of `asked`, one per configuration in order. In a run that remembers what the compiler answered
	 * (`OracleRunMemo`) a configuration whose current input already had its `-v` compile — the baseline `CompilerOracle.judging`
	 * takes — is answered from it, since the probe IS that compile; every probe spawned is filed for a later baseline.
	 */
	private static function remembered(asked: Array<OracleConfig>): Array<ProcessRun> {
		return PhaseTimings.measure('oracle coverage', rememberedTimed.bind(asked));
	}

	/** `remembered`, untimed. */
	private static function rememberedTimed(asked: Array<OracleConfig>): Array<ProcessRun> {
		final memo: Null<OracleRunMemo> = OracleRunMemo.of(asked);
		final before: Array<Null<String>> = memo == null ? [ for (_ in asked) null ] : memo.fingerprints(asked);
		final held: Array<Null<ProcessRun>> = [ for (i in 0...asked.length) memo?.coverageRun(asked[i], before[i]) ];
		final spawned: Array<Int> = [ for (i in 0...asked.length) if (held[i] == null) i ];
		final runs: Array<ProcessRun> = ProcessSpawn.runAll(
			[ for (i in spawned) { args: probeArgs(asked[i].hxml, asked[i].defines), cwd: asked[i].dir ?? Sys.getCwd() } ],
			PROBE_BUFFER, ProcessSpawn.parallelism()
		);
		final after: Array<Null<String>> = memo == null ? [] : memo.fingerprints(spawned.map(i -> asked[i]));
		return [ for (i in 0...asked.length) {
			final reused: Null<ProcessRun> = held[i];
			if (reused != null) {
				reused;
			} else {
				final k: Int = spawned.indexOf(i);
				memo?.file(asked[i], true, before[i], after[k], runs[k]);
				runs[k];
			}
		} ];
	}

	/** The decline sentence for a file the oracle's compile never reads. */
	private static function fileGap(size: Int): String {
		return 'the compiler oracle does not compile this file (its hxml reads $size source file(s), this one not among them)';
	}

	/** `memo`'s probe for `oracle`, taken and recorded now when the memo holds none for that configuration. */
	private static function probedFor(memo: OracleCoverageMemo, oracle: OracleConfig): CompiledSet {
		final held: Null<ConfigCoverage> = memo.probes.find(p -> sameConfig(p.config, oracle));
		if (held != null) return held.coverage;
		final unavailable: Null<String> = oracle.unavailable;
		final probed: OracleCoverage = unavailable == null ? probe(oracle.hxml, oracle.dir, oracle.defines) : unknown(unavailable);
		memo.probes.push({ config: oracle, coverage: probed });
		return probed;
	}

	/** Whether two configurations describe the same compile: one hxml, one directory, one define list in order. */
	private static function sameConfig(a: OracleConfig, b: OracleConfig): Bool {
		return OracleDeclaration.oracleKey(a) == OracleDeclaration.oracleKey(b);
	}

	#if (sys || nodejs)
	/**
	 * `dir` with exactly one trailing separator, so a `startsWith` test of a path against it
	 * cannot match a sibling directory that shares its name as a prefix.
	 */
	public static function directoryPrefix(dir: String): String {
		return dir.endsWith('/') ? dir : '$dir/';
	}

	/**
	 * One `haxe` spawn for the probe through the shared `ProcessSpawn` seam, refusing up front
	 * on a target that cannot honour the working directory: the compiler prints RELATIVE
	 * `Parsed` paths, and resolving them against a root it never ran in would build a
	 * plausible-looking set of wrong keys.
	 */
	private static function probeOutput(root: String, args: Array<String>): ProcessRun {
		return !ProcessSpawn.honoursCwd() && Path.normalize(root) != Path.normalize(Sys.getCwd()) ? {
			status: null,
			out: '',
			err: '',
			failure: 'the coverage probe cannot run haxe in $root on this target',
			overflowed: false
		} : reworded(ProcessSpawn.run(args, root, PROBE_BUFFER));
	}

	/**
	 * `run` with its failure re-worded rather than passed through: `ProcessSpawn` reports what the
	 * SPAWN could not do, and the caller turns every one of those into an UNKNOWN coverage, whose
	 * reader needs to know which of this project's compiles went missing.
	 */
	private static function reworded(run: ProcessRun): ProcessRun {
		return run.failure == '' ? run : {
			status: null,
			out: '',
			err: '',
			failure: 'the coverage probe ${run.failure}',
			overflowed: run.overflowed
		};
	}
	#end

}
