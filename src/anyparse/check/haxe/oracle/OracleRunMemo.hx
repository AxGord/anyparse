package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.oracle.OracleCache.OracleScan;
import anyparse.check.haxe.oracle.OracleServerPool.PoolBounds;
import anyparse.core.ContentHash;
import anyparse.core.EnvFlag;
import anyparse.proc.ProcessRun;
import anyparse.query.FileIdentity;
import anyparse.query.ReachLiveness.ReachConfiguration;
import anyparse.util.Compare;

using anyparse.util.Groups;
using anyparse.util.Arrays;

/** What a configuration's last fingerprint read, the memo's fingerprint of it, and whether the run had written nothing by then. */
private typedef MemoScan = { final fingerprint: String; final scan: OracleScan; final opening: Bool; }

/**
 * What the compiler already answered in THIS run, so a compile of a tree the run has already compiled is not paid twice.
 *
 * One run asks the same question of the same tree more than once: every `--fix` phase measures its own baseline, a
 * phase's coverage probe compiles the tree its baseline just compiled, and a revert returns the tree to a state an
 * earlier compile already judged. A finished spawn is filed under its configuration, under whether it was the `-v`
 * compile (`OracleCoverage.probeArgs` — the typecheck plus a print flag, so its status IS the typecheck's) or the plain
 * one (`CompilerOracle.oracleArgs`, whose streams a rejection quotes), and under a CONTENT fingerprint of what it reads
 * (`fingerprints`), which hashes every path the run may write afresh. A configuration is answered only once a `-v`
 * compile showed it reads nothing outside the directories that fingerprint walks. A run is filed only when its input
 * hashed the same before and after the compile — the build a `-v` compile carrying the define probe reported is filed
 * beside it (`fileBuild`) — and the memo never outlives the run: it hangs off the configurations the
 * lint command prepared for one run (`OracleConfig.runs`).
 *
 * What does outlive it is on disk, and speaks for the tree the run STARTED from alone (`readsStored`): the green baseline
 * each `-v` compile leaves for the next process (`OracleBaselineCache`), and the facts and builds stored beside it. Once a
 * run has written, whether the project still compiles is answered by its own compiles only, and what a build reads, which
 * admits an edit, by them alone from the start (`coverageRun`).
 */
@:nullSafety(Strict) final class OracleRunMemo implements OracleRunScope {

	/**
	 * Whether this run answers a baseline from the persisted report-mode cache when it can (`OracleCache`), so a
	 * configuration that cache already answers is not compiled ahead of time.
	 */
	public final persisted: Bool;

	/** The run's own warm servers, for its plain typechecks (`OracleServerPool`); none until a `--fix` run starts them. */
	public final servers: OracleServerPool;

	/**
	 * The grammar of the sources the configurations compile, which reads whether a source reads a define
	 * (`DefineReads`); null for a run whose facts compiles carry neither the `-v` typecheck nor the builds' probe.
	 */
	public final grammar: Null<GrammarPlugin>;

	private final _runs: Map<String, ProcessRun> = [];

	/** The build each `-v` compile of `_runs` reported (`ReachDefinesProbe.readRidden`), under that compile's key. */
	private final _builds: Map<String, ReachConfiguration> = [];

	/** The keys of `_runs` whose compile an earlier run made (`fileRecalled`). */
	private final _recalled: Array<String> = [];

	/** What each configuration's last fingerprint read (`fingerprints`), by `OracleDeclaration.oracleKey`. */
	private final _scans: Map<String, MemoScan> = [];

	/** The configurations a `-v` compile of this run showed to read nothing outside the directories their fingerprint walked. */
	private final _seen: Array<String> = [];

	/** The configurations a `-v` compile of this run showed to read a file outside them — never answered from here. */
	private final _blind: Array<String> = [];

	/** Every path this run may write — its lint scope and every file it created — read afresh at each fingerprint. */
	private final _written: () -> Array<String>;

	/** The digest of what the run may write (`writtenDigest`) before it wrote anything; null for a report, which writes nothing. */
	private final _opened: Null<String>;

	public function new(persisted: Bool, written: () -> Array<String>, ?grammar: GrammarPlugin, ?bounds: PoolBounds) {
		this.persisted = persisted;
		_written = written;
		_opened = persisted ? null : writtenDigest(written());
		servers = new OracleServerPool(written, null, bounds);
		this.grammar = grammar;
	}

	/**
	 * The run filed for `oracle`'s `-v` (`verbose`) or plain compile of the input `fingerprint` names, or null. Null too
	 * for a configuration no `-v` compile of this run has shown to read only what its fingerprint sees (`file`): a source
	 * the fingerprint cannot see can change with no fingerprint changing.
	 */
	public function run(oracle: OracleConfig, verbose: Bool, fingerprint: Null<String>): Null<ProcessRun> {
		if (fingerprint == null) return null;
		recall(oracle);
		final config: String = OracleDeclaration.oracleKey(oracle);
		return !_seen.contains(config) || _blind.contains(config) ? null : _runs[key(oracle, verbose, fingerprint)];
	}

	/**
	 * Whether what an earlier run stored on disk may answer this run now: always in a report, and in a `--fix` run only while the
	 * files it may write stand as they stood when it began. The stores share the verdict cache's holes (`OracleCache`), so they
	 * may say what the run STARTED from; whether the project still compiles after a write is the compiler's to say.
	 */
	public function readsStored(): Bool {
		return standsAsOpened(() -> writtenDigest(_written()));
	}

	/**
	 * Whether this memo holds either compile of `oracle` at `fingerprint` — what a caller compiling ahead of time asks
	 * before it spends a compile on a question already answered.
	 */
	public function holds(oracle: OracleConfig, fingerprint: Null<String>): Bool {
		return run(oracle, true, fingerprint) != null || run(oracle, false, fingerprint) != null;
	}

	/**
	 * File `run`, the `-v` (`verbose`) or plain compile of `oracle`, when it produced a status and its input hashed to
	 * `before` both before (`before`) and after (`after`) the compile: a tree that moved meanwhile produced a run about
	 * neither state. A cancelled run, or one that never started, is no answer and is never filed. A `-v` compile that rejects,
	 * of whichever input, first drops what earlier runs stored of a state before it (`OracleStores`).
	 */
	public function file(oracle: OracleConfig, verbose: Bool, before: Null<String>, after: Null<String>, run: ProcessRun): Void {
		if (verbose && run.cancelled != true && storable(oracle) && CompilerOracle.outcomeOf(run).match(Rejected(_)))
			OracleStores.forget(oracle);
		if (before == null || before != after || run.failure != '' || run.status == null || run.cancelled == true) return;
		if (verbose) {
			judgeReads(oracle, run);
			keep(oracle, before, run);
		}
		final id: String = key(oracle, verbose, before);
		_runs[id] = run;
		_recalled.remove(id);
	}

	/**
	 * File the `-v` compile of `oracle` an earlier run `stored` for the input `fingerprint` names, unless this run compiled that
	 * input itself. It answers the baseline as `file`'s does, and what the build reads only in a report (`coverageRun`).
	 */
	public function fileRecalled(oracle: OracleConfig, fingerprint: Null<String>, stored: () -> Null<ProcessRun>): Void {
		if (fingerprint == null) return;
		final id: String = key(oracle, true, fingerprint);
		if (_runs.exists(id)) return;
		final run: Null<ProcessRun> = stored();
		if (run == null) return;
		judgeReads(oracle, run);
		_runs[id] = run;
		_recalled.push(id);
	}

	/**
	 * The `-v` compile that may say which files `oracle`'s build reads: `run`'s, but in a `--fix` run never an earlier run's. A
	 * build can come to read other files with no fingerprint changing (`OracleCache`'s holes), and an edit in a file it no longer
	 * reads would pass as verified by a compile that never saw it.
	 */
	public function coverageRun(oracle: OracleConfig, fingerprint: Null<String>): Null<ProcessRun> {
		final held: Null<ProcessRun> = run(oracle, true, fingerprint);
		return fingerprint == null || (!persisted && _recalled.contains(key(oracle, true, fingerprint))) ? null : held;
	}

	/**
	 * File `configuration`, the build the `-v` compile of `oracle` filed beside it reported, under the same conditions
	 * as that compile (`file`): it is answered exactly when that compile is (`builds`).
	 */
	public function fileBuild(oracle: OracleConfig, before: Null<String>, after: Null<String>, configuration: ReachConfiguration): Void {
		if (before == null || before != after) return;
		_builds[key(oracle, true, before)] = configuration;
	}

	/**
	 * The build each configuration of `oracles` reported for the input it reads now, or null for one this run has not
	 * compiled that input of with the builds' probe, or cannot answer from here (`run`).
	 */
	public function builds(oracles: Array<OracleConfig>): Array<Null<ReachConfiguration>> {
		if (!_builds.keys().hasNext()) return [ for (_ in oracles) null ];
		final now: Array<Null<String>> = fingerprints(oracles);
		return [ for (i in 0...oracles.length) {
			final fingerprint: Null<String> = now[i];
			fingerprint == null || run(oracles[i], true, fingerprint) == null ? null : _builds[key(oracles[i], true, fingerprint)];
		} ];
	}

	/**
	 * The fingerprint of each configuration of `oracles`, in order — null for one that is unavailable or cannot be
	 * fingerprinted, which the memo then neither answers nor files. It is `OracleCache.scanned`'s, joined with a hash of
	 * every path this run may write read NOW: the scan may reuse a library directory's hashes from earlier in the process,
	 * and a project whose sources arrive through `-lib` would then hash an edited file at its old content. A source every
	 * configuration reads is read once.
	 */
	public function fingerprints(oracles: Array<OracleConfig>): Array<Null<String>> {
		final contents: Map<String, String> = [];
		final walks: Map<String, Map<String, String>> = [];
		final digest: String = writtenDigest(_written());
		return [ for (oracle in oracles) {
			final scan: Null<OracleScan> = oracle.unavailable == null
				? OracleCache.scanned(oracle.hxml, oracle.dir, oracle.defines, contents, walks) : null;
			if (scan == null) {
				null;
			} else {
				final taken: OracleScan = scan;
				final read: MemoScan = {
					fingerprint: ContentHash.md5('${taken.fingerprint}\n$digest'),
					scan: taken,
					opening: standsAsOpened(() -> digest)
				};
				_scans[OracleDeclaration.oracleKey(oracle)] = read;
				read.fingerprint;
			}
		} ];
	}

	/** `readsStored` for the `digest` of what the run may write; `APQ_NO_ORACLE_CACHE` makes it false, in a report too. */
	private function standsAsOpened(digest: () -> String): Bool {
		return !EnvFlag.isSet('APQ_NO_ORACLE_CACHE') && (persisted || digest() == _opened);
	}

	/**
	 * File the `-v` compile of `oracle` an earlier run stored for the input it was last fingerprinted at (`OracleBaselineCache`),
	 * only where a stored answer may speak (`readsStored`) and never over a compile of this run's own.
	 */
	private function recall(oracle: OracleConfig): Void {
		final taken: Null<MemoScan> = _scans[OracleDeclaration.oracleKey(oracle)];
		if (taken == null || !taken.opening || !storable(oracle)) return;
		final input: String = taken.scan.fingerprint;
		fileRecalled(oracle, taken.fingerprint, OracleBaselineCache.load.bind(oracle, input));
	}

	/**
	 * Store the `-v` compile `run` of `oracle` at `fingerprint` for a later run (`OracleBaselineCache`). A tree this run already
	 * wrote is stored too — it is what the next process starts from — unless the write reached a directory hashed once per
	 * process (`OracleScan.libraries`), whose files the fingerprint would still name at their old text.
	 */
	private function keep(oracle: OracleConfig, fingerprint: String, run: ProcessRun): Void {
		final taken: Null<MemoScan> = _scans[OracleDeclaration.oracleKey(oracle)];
		if (taken == null || taken.fingerprint != fingerprint || !storable(oracle)) return;
		if (taken.opening || !writesLibrary(taken.scan)) OracleBaselineCache.store(oracle, taken.scan, run);
	}

	/** Whether a path the run may write lies in a directory `scan` hashed once per process. */
	private function writesLibrary(scan: OracleScan): Bool {
		final cwd: String = Sys.getCwd();
		final libraries: Array<String> = scan.libraries.map(dir -> OracleCoverage.directoryPrefix(FileIdentity.canonical(cwd, dir)));
		return _written().exists(path -> {
			final file: String = FileIdentity.canonical(cwd, path);
			libraries.exists(dir -> file.startsWith(dir));
		});
	}

	/**
	 * Record what the successful `-v` compile `run` of `oracle` read: every `Parsed` file inside a directory its fingerprint
	 * walked makes the configuration answerable, one outside makes it blind for the rest of the run.
	 */
	private function judgeReads(oracle: OracleConfig, run: ProcessRun): Void {
		final config: String = OracleDeclaration.oracleKey(oracle);
		if (run.status != 0 || _blind.contains(config)) return;
		final base: String = oracle.dir ?? Sys.getCwd();
		final roots: Array<String> = [
			for (dir in _scans[config]?.scan.roots ?? []) OracleCoverage.directoryPrefix(FileIdentity.canonical(base, dir))
		];
		final read: Array<String> = OracleCoverage.parsedPaths(run.out);
		final inside: Bool = read.length > 0 && read.foreach(path -> {
			final file: String = FileIdentity.canonical(base, path);
			roots.exists(dir -> file.startsWith(dir));
		});
		if (inside)
			_seen.pushUnique(config);
		else
			_blind.push(config);
	}

	/** The memo the configurations of `oracles` carry, or null when none does — every configuration outside a lint run. */
	public static function of(oracles: Array<OracleConfig>): Null<OracleRunMemo> {
		return oracles.findMap(oracle -> Std.downcast(oracle.runs, OracleRunMemo));
	}

	/** `oracles` carrying `memo`, every other field as it was — the configurations one run compiles with. */
	public static function attach(oracles: Array<OracleConfig>, memo: OracleRunMemo): Array<OracleConfig> {
		return [ for (oracle in oracles) {
			// a copy of every field, so one added to `OracleConfig` later is carried without a line here
			final carried: OracleConfig = Reflect.copy(oracle) ?? throw 'a configuration could not be copied';
			carried.runs = memo;
			carried;
		} ];
	}

	/** Whether `oracle`'s compile is its hxml's own: neither raced by its generation nor given modules beside it. */
	private static function storable(oracle: OracleConfig): Bool {
		return oracle.raced == null && (oracle.modules ?? []).length == 0;
	}

	private static function key(oracle: OracleConfig, verbose: Bool, fingerprint: String): String {
		return '${verbose ? 'v' : 'p'}\n${OracleDeclaration.oracleKey(oracle)}\n$fingerprint';
	}

	/** One hash over every path of `paths` and its content now — `absent` for one that does not exist. */
	private static function writtenDigest(paths: Array<String>): String {
		final sorted: Array<String> = paths.copy();
		sorted.sort(Compare.compareString);
		final lines: Array<String> = [ for (path in sorted) {
			final text: Null<String> = try sys.io.File.getContent(path) catch (exception: haxe.Exception) null;
			'$path ${text == null ? 'absent' : ContentHash.md5(text)}';
		} ];
		return ContentHash.md5(lines.join('\n'));
	}

}
