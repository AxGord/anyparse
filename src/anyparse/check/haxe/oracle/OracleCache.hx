package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.core.ContentHash;
import anyparse.core.TempScratch;
import anyparse.grammar.json.JsonFormat;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.query.ConfigFinder;
import anyparse.query.FileIdentity;
import anyparse.query.OracleProvider.OracleOutcome;
import anyparse.query.ProjectState;
import anyparse.util.Compare;
import haxe.io.Path;

using anyparse.util.Groups;

/**
 * The compile-input tokens one hxml's TEXT declares: its `-cp` classpath roots, its
 * `-lib` library names (version suffix stripped) and the further hxml files it
 * includes. Paths are returned exactly as written — resolving them is the caller's
 * job, because a bare hxml-include line and a `-cp` entry both resolve against the
 * process CWD rather than the including file's directory.
 */
typedef HxmlRefs = { final classPaths: Array<String>; final libs: Array<String>; final includes: Array<String>; }

/**
 * What one fingerprint (`OracleCache.scanned`) read: the fingerprint, the directories it walked, every source it
 * hashed, by its absolute path, with the hash, and the directories among them whose hashes are taken once per process
 * (`libraries`): a file written there since is still hashed at its old text.
 */
typedef OracleScan = {
	final fingerprint: String;
	final roots: Array<String>;
	final hashed: Map<String, String>;
	final libraries: Array<String>;
}

/**
 * What one `haxe -v … --interp` probe reported about the toolchain: the classpath
 * directories the compiler itself named and its `Defines:` line. `ok` is false for
 * every probe that could not be believed (no `haxe`, a non-zero status, a missing
 * line) — a failed probe is memoised exactly like a successful one, so a machine
 * without a compiler pays the spawn once per process instead of once per lookup.
 */
private typedef CompilerProbe = { final ok: Bool; final dirs: Array<String>; final defines: String; }

/**
 * The hxml include chain of one compile input: a manifest line per hxml visited (in
 * discovery order) plus the union of the classpath roots and library names the chain
 * declares. Roots are absolute and normalised; library names are bare.
 */
private typedef HxmlChain = { final lines: Array<String>; final classPaths: Array<String>; final libs: Array<String>; }

/**
 * A CONTENT-ADDRESSED verdict cache for the report-mode compiler oracle: one
 * fingerprint over everything `haxe <hxml> --no-output` would read, and one persisted
 * verdict per (hxml, cwd, defines) triple. On a hit no compiler is spawned at all.
 *
 * ## Why it exists
 *
 * The oracle is a PROJECT-WIDE typecheck on every invocation, regardless of how narrow
 * the lint scope is, and `tools/battery.sh` paid it twice, since its `build` step had
 * typechecked the same hxml a minute earlier. Deriving the whole fingerprint instead —
 * the compiler probe below plus a content hash of every source — costs orders of
 * magnitude less than the typecheck. That ratio is the entire argument for this class.
 *
 * ## What the fingerprint covers
 *
 *  - a format tag, so a change to the scheme itself invalidates every stored record;
 *  - the configuration's own extra defines, which decide which `#if` arms the compile even
 *    reads;
 *  - the compiler's own `Defines:` line, which carries the Haxe version and the
 *    resolved version of every library on the command line;
 *  - every hxml in the include chain, by path AND content hash;
 *  - every `.hx` file under every classpath directory, by path and content hash,
 *    sorted by path. The directory list is the chain's own `-cp` roots UNION the
 *    entries of the `Classpath:` line the compiler reports for the chain's `-lib` set.
 *
 * That last union is what closes the haxelib hole: the library directories are not
 * guessed from a naming convention, the COMPILER names them, so transitive
 * dependencies, `extraLibs` and the Haxe std all enter the key by content. One
 * `haxe -v <-lib …> --interp Std` spawn buys it: `Std` only gives the compiler a
 * module to type, and with no `-main` nothing is ever executed.
 *
 * ## What it does NOT cover — the residual holes, plainly
 *
 *  - NON-`.hx` inputs a macro reads at compile time: an `-resource` payload, a
 *    compile-time `File.getContent`, a JSON/table file a `@:build` macro parses. Their
 *    content is invisible to the key, so editing one leaves a hit stale.
 *  - a classpath added at compile time by a `--macro` call, a dot directory, a tree past the walk's
 *    depth: none is hashed, so a verdict whose compile PARSED a file there is never stored (`readsHashed`).
 *  - environment-supplied defines (a `-D` computed by the caller's shell, a define a
 *    macro sets from `Sys.getEnv`): the `Defines:` line is captured from the PROBE's
 *    environment, which need not be the lint run's.
 *  - a source tree nested deeper than 32 directories below a classpath root: the walk
 *    caps its recursion there so a symlink loop terminates, and anything past the cap is
 *    simply absent from the key.
 *
 * Each of those is a hole that would make a hit stale, and together they are the whole
 * reason this cache is a REPORT-MODE fast path and nothing more. `--fix` never consults
 * it for an ACCEPTANCE: `FixVerifier` writes files and then asks whether the project still compiles, a
 * question only a real compiler run may answer, so it calls `CompilerOracle` directly. What it may read from disk is about the
 * tree it began on, before any write (`OracleRunMemo.readsStored`).
 * What it may remember is a REJECTION of one exact edit (`RejectedFixes`), keyed on `inputsFingerprint`.
 *
 * ## Why mtime is banned here
 *
 * Only content is hashed — never a modification time, never a size. This project has
 * already paid for the alternative: the compilation server decides staleness by mtime
 * at ONE-SECOND granularity, so a write landing in the same second as the compile that
 * read the file is invisible and stays invisible, freezing a module at its previous
 * content indefinitely — a broken build reported as clean; see the `CompilerServer`
 * class doc, section "Why linted files are invalidated first". A content hash cannot
 * have that failure mode.
 *
 * ## Every doubt falls through
 *
 * `fingerprint` returns null and `lookup` returns null for EVERY condition they cannot
 * answer under: an unreadable hxml, a probe that did not run or did not report, a
 * missing or corrupt record, a fingerprint that does not match, a target with no
 * filesystem. The caller then runs the real oracle, so the cache can only ever change
 * what a verdict COSTS. `Unavailable` is never stored — it says the oracle could not
 * run, which is not a fact about the tree.
 */
@:nullSafety(Strict) final class OracleCache {

	/**
	 * Output buffer for the toolchain probe, in bytes. The probe is small — `haxe -v -lib …
	 * --interp Std` prints a classpath, a defines line and the std modules it typed — but it
	 * shared node's 1 MiB default with the typecheck spawn until both moved onto
	 * `ProcessSpawn`, and an overflow there is silent by construction: it comes back as a
	 * launch error, `probeOutput` answers `''`, `runCompilerProbe` reads that as "not
	 * believed", and the CACHE simply stops working with nothing said.
	 */
	private static inline final PROBE_BUFFER: Int = 256 * 1024 * 1024;

	/** Cap on hxml files followed through include lines — a cycle guard's partner, so a pathological chain cannot spin. */
	private static inline final MAX_HXML_CHAIN: Int = 32;

	/** Cap on classpath-walk recursion depth, so a symlink loop terminates instead of hanging the lint. */
	private static inline final MAX_DIR_DEPTH: Int = 32;

	/** The scheme tag in every manifest: bump it and every stored record misses, which is the point. */
	private static final FORMAT_TAG: String = 'apq-oracle-cache v2';

	/**
	 * Per-process memo of the compiler probe, keyed by compile root + library
	 * set — it depends on the toolchain, never on the tree under lint.
	 */
	private static final probeMemo: Map<String, CompilerProbe> = [];

	/** Per-process memo of a directory's `.hx` content hashes, populated ONLY for the compiler's own installation dirs — see `mergeDir`. */
	private static final dirMemo: Map<String, Map<String, String>> = [];

	/**
	 * The whole `Defines: …` line of a `haxe -v` stdout — one string carrying the
	 * compiler version and every resolved library version — or null when it is absent.
	 * Pure.
	 */
	public static inline function probeDefines(verboseStdout: String): Null<String> {
		return firstLineStartingWith(verboseStdout, 'Defines:');
	}

	/**
	 * The content fingerprint of everything `haxe <-D …> <hxml> --no-output` would read, or
	 * null when it cannot be computed honestly — an unreadable first hxml, a compiler
	 * probe that did not answer, or a target with no filesystem. Null means "no cache",
	 * never "unchanged".
	 *
	 * The `defines` are part of the key because they are part of the COMPILE: two
	 * configurations sharing one hxml and differing only in a define are two different
	 * typechecks with two different verdicts, and a key blind to them would answer one
	 * configuration's question with the other's stored answer.
	 */
	public static function fingerprint(hxml: String, cwd: Null<String>, ?defines: Array<String>, ?memo: Map<String, String>): Null<String> {
		return scanned(hxml, cwd, defines, memo)?.fingerprint;
	}

	/**
	 * `fingerprint`, and the directories its manifest walked — the compile root, the chain's `-cp` roots and the
	 * compiler's `Classpath:` entries, absolute. A file the compile reads outside them (a `--macro addClassPath` directory)
	 * is one the fingerprint cannot see; `OracleRunMemo` asks this to know when it may not answer.
	 */
	public static function scanned(
		hxml: String, cwd: Null<String>, ?defines: Array<String>, ?memo: Map<String, String>, ?walks: Map<String, Map<String, String>>
	): Null<OracleScan> {
		#if (sys || nodejs)
		final root: String = cwd ?? Sys.getCwd();
		final chain: Null<HxmlChain> = scanHxmlChain(root, hxml);
		if (chain == null) return null;
		final probe: CompilerProbe = compilerProbe(root, chain.libs);
		final hashed: Map<String, String> = [];
		return probe.ok ? {
			fingerprint: ContentHash.md5(buildManifest(root, chain, probe, defines ?? [], memo, walks, hashed).join('\n')),
			roots: [root].concat(rootsOf(root, chain, probe)),
			hashed: hashed,
			libraries: probe.dirs.map(dir -> absolute(root, dir))
		} : null;
		#else
		return null;
		#end
	}

	/**
	 * Everything one build compiles with EXCEPT its source files: the scheme tag, the compiler's `Defines:` line (Haxe and
	 * library versions), the configuration's defines and the hxml include chain by content. Null whenever `fingerprint`
	 * would be. It is the part of the compile input a record about one candidate edit may be keyed on without the whole
	 * tree: an edit's verdict survives another file's change, never a change of the compiler, a library, a define or an hxml.
	 */
	public static function inputsFingerprint(hxml: String, cwd: Null<String>, ?defines: Array<String>): Null<String> {
		#if (sys || nodejs)
		final root: String = cwd ?? Sys.getCwd();
		final chain: Null<HxmlChain> = scanHxmlChain(root, hxml);
		if (chain == null) return null;
		final probe: CompilerProbe = compilerProbe(root, chain.libs);
		return probe.ok ? ContentHash.md5(inputLines(chain, probe, defines ?? []).join('\n')) : null;
		#else
		return null;
		#end
	}

	/**
	 * The verdict stored for this (hxml, cwd) pair, but ONLY when it was recorded under
	 * the very fingerprint passed in. Null for a missing file, unparseable JSON, a
	 * record missing a field, an unknown verdict word, or any fingerprint mismatch —
	 * each of which means the caller must ask the compiler itself.
	 */
	public static function lookup(hxml: String, cwd: Null<String>, fingerprint: String, ?defines: Array<String>): Null<OracleOutcome> {
		#if (sys || nodejs)
		final record: Null<OracleVerdictRecord> = readRecord(cacheFile(hxml, cwd, defines));
		return record != null && record.fingerprint == fingerprint ? storedOutcome(record) : null;
		#else
		return null;
		#end
	}

	/**
	 * Persist an OBSERVED verdict under `fingerprint`, overwriting whatever this pair
	 * held — one file per (hxml, cwd), so the temp dir cannot grow without bound.
	 * `Unavailable` is never written: it reports that the oracle could not run, which
	 * says nothing about the tree. A write failure is swallowed, because an unwritable
	 * temp dir may cost the next run a typecheck but must never cost it a verdict.
	 */
	public static function store(
		hxml: String, cwd: Null<String>, fingerprint: String, outcome: OracleOutcome, ?defines: Array<String>
	): Void {
		#if (sys || nodejs)
		final record: Null<OracleVerdictRecord> = switch outcome {
			case Confirmed: { fingerprint: fingerprint, verdict: 'confirmed', errors: '' };
			case Rejected(errors): { fingerprint: fingerprint, verdict: 'rejected', errors: errors };
			case Unavailable(_): null;
		};
		if (record == null) return;
		final path: String = cacheFile(hxml, cwd, defines);
		if (path == '') return;
		final text: String = OracleVerdictRecordWriter.write(record, JsonFormat.instance.compactWriteOptions);
		try sys.io.File.saveContent(path, text) catch (_exception: haxe.Exception) {
			// Swallowed on purpose: see the doc comment above.
		}
		#end
	}

	/**
	 * Where this (hxml, cwd, defines) triple's record lives — one file under the OS temp dir,
	 * named by a hash of the triple. The defines are in the name and not only in the
	 * fingerprint, so two configurations sharing an hxml hold two records instead of
	 * overwriting one another's. Mirrors `CompilerServer.stateFile`; `''` on a target with
	 * no filesystem, which every caller here reads as "no store".
	 */
	public static function cacheFile(hxml: String, cwd: Null<String>, ?defines: Array<String>): String {
		#if (sys || nodejs)
		final key: String = '${absolute(cwd ?? Sys.getCwd(), hxml)}|${cwd ?? ''}|${(defines ?? []).join(' ')}';
		return Path.join([TempScratch.root(), 'apq-oracle-verdict-${ContentHash.md5(key)}.json']);
		#else
		return '';
		#end
	}

	/**
	 * The keys of the fix candidates `RejectedFixes` recorded as compiler-rejected in the ledger at `path` (`rejectsFile`),
	 * oldest first. Empty for a missing, unreadable or wrong-shaped file — every doubt answers "nothing recorded".
	 */
	public static function rejectedKeys(path: String): Array<String> {
		#if (sys || nodejs)
		final record: Null<RejectedFixRecord> = try
			fileExists(path) ? RejectedFixRecordParser.parse(sys.io.File.getContent(path)) : null
		catch (_exception: haxe.Exception)
			null;
		return record?.rejects ?? [];
		#else
		return [];
		#end
	}

	/**
	 * Replace the project's ledger with `keys`, making the project's state directory when it has none; a write failure is
	 * swallowed, since it costs a later run a compile, never a verdict.
	 */
	public static function storeRejectedKeys(path: String, keys: Array<String>): Void {
		#if (sys || nodejs)
		final text: String = RejectedFixRecordWriter.write({ rejects: keys }, JsonFormat.instance.compactWriteOptions);
		final dir: String = Path.directory(path);
		try {
			sys.FileSystem.createDirectory(dir);
			sys.io.File.saveContent(path, text);
			ProjectState.ignoreItself(dir);
		} catch (_exception: haxe.Exception) {
			// Swallowed on purpose: see the doc comment above.
		}
		#end
	}

	/** Delete the project's ledger; a file that cannot be removed is no worse than one that was never consulted. */
	public static function dropRejectedKeys(path: String): Void {
		#if (sys || nodejs)
		try if (fileExists(path)) sys.FileSystem.deleteFile(path) catch (_exception: haxe.Exception) {
			// Swallowed on purpose: see the doc comment above.
		}
		#end
	}

	/**
	 * The ledger of rejected fix candidates of the PROJECT one build belongs to, `''` on a target with no filesystem: a file
	 * in the state directory (`ProjectState`) of the nearest directory at or above the build's compile directory holding `.git`,
	 * `haxelib.json` or `apq.json` — never of the process's working directory, so a run started elsewhere meets the same one,
	 * and not in the OS temp dir, which a reboot empties while the project's sources stand unchanged.
	 */
	public static function rejectsFile(oracle: OracleConfig): String {
		#if (sys || nodejs)
		final base: String = FileIdentity.realPath(compileDir(oracle));
		final home: String = ConfigFinder.projectRoot(base, ConfigFinder.PROJECT_ROOT_MARKERS.concat(['apq.json'])) ?? base;
		return Path.join([ProjectState.dirOf(home), 'oracle-rejects.json']);
		#else
		return '';
		#end
	}

	/**
	 * The `-cp` / `-lib` / hxml-include arguments of one hxml's text (`hxmlArgs`). Pure — no filesystem, no process — so
	 * the grammar is unit-testable on its own. A flag's value is the argument after it, wherever the hxml wrote it.
	 */
	public static function hxmlRefs(text: String): HxmlRefs {
		final classPaths: Array<String> = [];
		final libs: Array<String> = [];
		final includes: Array<String> = [];
		final args: Array<String> = hxmlArgs(text);
		var i: Int = 0;
		while (i < args.length) {
			final arg: String = args[i];
			final value: Null<String> = i + 1 < args.length ? args[i + 1] : null;
			switch arg {
				case '-cp', '-p', '--class-path':
					if (value != null) classPaths.push(value);
					i += 2;
				case '-lib', '-L', '--library':
					if (value != null) libs.push(libName(value));
					i += 2;
				case _:
					if (!arg.startsWith('-') && arg.endsWith('.hxml')) includes.push(arg);
					i++;
			}
		}
		return { classPaths: classPaths, libs: libs, includes: includes };
	}

	/**
	 * The arguments one hxml's text hands the compiler, in order, read the way Haxe 4.3 reads an hxml (verified on
	 * 4.3.7): each line trimmed and unquoted, an empty line or one whose first character is `#` dropped, a line starting
	 * with `-` split ONCE, at its first space, into the flag and its trimmed, unquoted value, and any other line one
	 * argument. So `-cp a -cp b` is ONE classpath `a -cp b`, `-cp<TAB>src` is one unknown option, a `#` after a value is
	 * part of it, and a flag's value may stand alone on the next line.
	 */
	public static function hxmlArgs(text: String): Array<String> {
		final out: Array<String> = [];
		for (rawLine in text.split('\n')) {
			final line: String = unquote(rawLine.trim());
			if (line == '' || line.startsWith('#')) continue;
			final space: Int = line.startsWith('-') ? line.indexOf(' ') : -1;
			if (space < 0) {
				out.push(line);
				continue;
			}
			out.push(unquote(line.substring(0, space)));
			out.push(unquote(line.substring(space + 1).trim()));
		}
		return out;
	}

	/**
	 * The non-empty entries of a `haxe -v` `Classpath:` line, split on `;` — the
	 * compiler's own account of where it will look for sources. Empty array when the
	 * line is absent, so an unrecognised compiler output degrades to "nothing probed"
	 * rather than to a wrong key. Pure.
	 */
	public static function probeDirs(verboseStdout: String): Array<String> {
		final line: Null<String> = firstLineStartingWith(verboseStdout, 'Classpath:');
		if (line == null) return [];
		final payload: String = line.substr('Classpath:'.length);
		return [ for (entry in payload.split(';')) if (entry.trim() != '') entry.trim() ];
	}

	/**
	 * `store`, but only when the compile input still hashes to `fingerprint` — the fingerprint taken BEFORE the compile.
	 * A tree that moved while the compiler ran (an editor saving, another run regenerating an hxml) produced a verdict
	 * about neither state, and filing it under the old fingerprint would hand it to the next run of
	 * the old tree. Only, too, when every file the compile parsed (`parsed`, its `-v` lines) is one
	 * the fingerprint hashed (`readsHashed`); null `parsed` stores nothing. Answers whether it stored.
	 */
	public static function storeIfUnchanged(
		hxml: String, cwd: Null<String>, fingerprint: String, outcome: OracleOutcome, defines: Null<Array<String>>,
		memo: Null<Map<String, String>>, parsed: Null<Array<String>>
	): Bool {
		final after: Null<OracleScan> = scanned(hxml, cwd, defines, memo);
		if (after == null || after.fingerprint != fingerprint || !readsHashed(cwd ?? Sys.getCwd(), parsed, after.hashed)) return false;
		store(hxml, cwd, fingerprint, outcome, defines);
		return true;
	}

	/**
	 * Whether the compile run from `root` that printed `parsed` read only files a fingerprint hashed (`scanned`'s `hashed`),
	 * compared link-resolved: one it did not hash — in a dot directory, past the walk's depth, on a classpath a macro added —
	 * can change with no fingerprint changing, so nothing that compile answered may be kept under it. False for no list.
	 */
	public static function readsHashed(root: String, parsed: Null<Array<String>>, hashed: Map<String, String>): Bool {
		#if (sys || nodejs)
		if (parsed == null || parsed.length == 0) return false;
		final read: Array<String> = parsed.map(path -> FileIdentity.canonical(root, path));
		if ([ for (path in read) if (!hashed.exists(path)) path ].length == 0) return true;
		final resolved: Map<String, String> = [ for (path => hash in hashed) FileIdentity.canonical(root, path) => hash ];
		return [ for (path in read) if (!resolved.exists(path)) path ].length == 0;
		#else
		return false;
		#end
	}

	/**
	 * The class-path roots `hxml`'s include chain declares with `-cp`, absolute and normalised, compiled from `cwd` — the
	 * process cwd's implicit root and library roots excluded; empty when the chain cannot be read.
	 */
	public static function classPaths(hxml: String, cwd: Null<String>): Array<String> {
		return #if (sys || nodejs) scanHxmlChain(cwd ?? Sys.getCwd(), hxml)?.classPaths ?? [] #else [] #end;
	}

	/**
	 * The one answer to "which directories does the build `hxml` read a module from besides its compile directory": its explicit `-cp`
	 * roots (as the hxml spells them) and the compiler's own (the standard library and the libraries it names, absolute). Null when the
	 * compiler could not be asked, which no caller may read as "none".
	 */
	public static function classRoots(hxml: String, cwd: Null<String>): Null<Array<String>> {
		#if (sys || nodejs)
		final root: String = cwd ?? Sys.getCwd();
		final chain: Null<HxmlChain> = scanHxmlChain(root, hxml);
		if (chain == null) return null;
		final probe: CompilerProbe = compilerProbe(root, chain.libs);
		return probe.ok ? rootsOf(root, chain, probe) : null;
		#else
		return null;
		#end
	}

	/** The absolute directory one build compiles in: its `dir`, else its hxml's directory, else the process's working directory. */
	public static function compileDir(oracle: OracleConfig): String {
		#if (sys || nodejs)
		final cwd: String = Sys.getCwd();
		return absolute(cwd, oracle.dir ?? (Path.directory(oracle.hxml) == '' ? cwd : Path.directory(oracle.hxml)));
		#else
		return '';
		#end
	}

	/** The library name of a `-lib` token, with any `:version` suffix stripped. */
	private static function libName(token: String): String {
		final colon: Int = token.indexOf(':');
		return colon < 0 ? token : token.substr(0, colon);
	}

	/** `s` without the double quotes that enclose the whole of it, as the compiler unquotes an hxml argument. */
	private static function unquote(s: String): String {
		return s.length >= 2 && s.startsWith('"') && s.endsWith('"') ? s.substring(1, s.length - 1) : s;
	}

	/** The first trimmed line of `text` starting with `prefix`, or null when there is none. */
	private static function firstLineStartingWith(text: String, prefix: String): Null<String> {
		for (raw in text.split('\n')) {
			final line: String = raw.trim();
			if (line.startsWith(prefix)) return line;
		}
		return null;
	}

	private static function rootsOf(root: String, chain: HxmlChain, probe: CompilerProbe): Array<String> {
		return chain.classPaths.concat(probe.dirs.map(dir -> absolute(root, dir)));
	}

	#if (sys || nodejs)
	/** The record stored at `path`, or null when there is none, it cannot be read, or its bytes are not JSON at all. */
	private static function readRecord(path: String): Null<OracleVerdictRecord> {
		if (path == '' || !fileExists(path)) return null;
		final text: Null<String> = readText(path);
		return text == null ? null : parseRecord(text);
	}

	/** The record `text` holds, null for bytes that do not parse or do not have its shape. */
	private static function parseRecord(text: String): Null<OracleVerdictRecord> {
		return try OracleVerdictRecordParser.parse(text) catch (_exception: haxe.Exception) null;
	}

	/**
	 * The outcome one record carries — null for an unknown verdict word or a rejection
	 * with no error text, so a truncated or hand-edited record falls through to the real
	 * compiler instead of being believed.
	 */
	private static function storedOutcome(record: OracleVerdictRecord): Null<OracleOutcome> {
		return switch record.verdict {
			case 'confirmed': Confirmed;
			case 'rejected':
				final errors: Null<String> = record.errors;
				errors == null ? null : Rejected(errors);
			case _: null;
		};
	}

	/**
	 * Follow the hxml include chain from `hxml`, collecting a manifest line per file
	 * plus the classpath roots and library names declared anywhere in it. Both a `-cp`
	 * entry and a bare hxml-include line resolve against the compile ROOT, not against
	 * the including file's directory — that is how the compiler resolves them, verified.
	 * Null only when the FIRST hxml cannot be read: it IS the compile input, so without
	 * it there is nothing to key on. A missing include below it is the compiler's
	 * problem to report, not the key's to guess at.
	 */
	private static function scanHxmlChain(root: String, hxml: String): Null<HxmlChain> {
		final queue: Array<String> = [absolute(root, hxml)];
		final lines: Array<String> = [];
		final classPaths: Array<String> = [];
		final libs: Array<String> = [];
		var i: Int = 0;
		while (i < queue.length) {
			// A truncated chain would key on only part of the compile input, which is a stale
			// hit waiting to happen — so an absurdly long chain refuses the whole fingerprint
			// rather than hashing a prefix of it.
			if (i >= MAX_HXML_CHAIN) return null;
			final path: String = queue[i];
			i++;
			final text: Null<String> = readText(path);
			if (text == null) {
				if (lines.length == 0) return null;
				continue;
			}
			lines.push('hxml $path ${ContentHash.md5(text)}');
			mergeRefs(root, hxmlRefs(text), queue, classPaths, libs);
		}
		return { lines: lines, classPaths: classPaths, libs: libs };
	}

	/**
	 * Fold one hxml's refs into the chain's accumulators, absolutising paths against the
	 * compile root and deduping — the queue's dedupe is also the include-cycle guard.
	 */
	private static function mergeRefs(
		root: String, refs: HxmlRefs, queue: Array<String>, classPaths: Array<String>, libs: Array<String>
	): Void {
		for (classPath in refs.classPaths) {
			final dir: String = absolute(root, classPath);
			classPaths.pushUnique(dir);
		}
		libs.pushAllUnique(refs.libs);
		for (include in refs.includes) {
			final next: String = absolute(root, include);
			queue.pushUnique(next);
		}
	}

	/**
	 * The manifest the fingerprint hashes: the tag, the compiler's defines, the hxml
	 * chain, then every reachable `.hx` file by path and content hash, sorted by path.
	 */
	private static function buildManifest(
		root: String, chain: HxmlChain, probe: CompilerProbe, defines: Array<String>, memo: Null<Map<String, String>>,
		walks: Null<Map<String, Map<String, String>>>, files: Map<String, String>
	): Array<String> {
		// The compile directory is on the compiler's classpath IMPLICITLY — it is the empty
		// entry in the `Classpath:` line, which `probeDirs` drops. A module dropped next to the
		// hxml is compiled like any other, so it has to enter the key; walking the root first
		// also means the declared `-cp` roots beneath it cost only their directory scan.
		mergeDir(files, root, false, memo, walks);
		for (dir in chain.classPaths) mergeDir(files, dir, false, memo, walks);
		for (dir in probe.dirs) mergeDir(files, absolute(root, dir), true, memo, walks);
		final fileLines: Array<String> = [ for (path => hash in files) '$path $hash' ];
		fileLines.sort(Compare.compareString);
		return inputLines(chain, probe, defines).concat(fileLines);
	}

	/** The manifest lines that are no source file: the scheme tag, the compiler's defines, the configuration's defines, the hxml chain. */
	private static function inputLines(chain: HxmlChain, probe: CompilerProbe, defines: Array<String>): Array<String> {
		return [FORMAT_TAG, probe.defines, 'oracle-defines ${defines.join(' ')}'].concat(chain.lines);
	}

	/**
	 * Merge one directory's `.hx` content hashes into the manifest set.
	 *
	 * `memoise` is true ONLY for directories the compiler probe named — the Haxe std,
	 * `extraLibs`, the haxelib installs. Those are the toolchain's own installation,
	 * which a single lint process never edits, so hashing them once per process is
	 * honest and is what keeps the test suite from re-reading the 2625-file std for
	 * every oracle test. The hxml's own `-cp` roots are never memoised: they ARE the
	 * tree under lint, and re-reading them every time is the whole point of the key.
	 */
	private static function mergeDir(
		into: Map<String, String>, dir: String, memoise: Bool, memo: Null<Map<String, String>>,
		walks: Null<Map<String, Map<String, String>>>
	): Void {
		if (!memoise && walks == null) {
			// Straight into the shared set, so a file an enclosing root already hashed is
			// skipped instead of read a second time — which is what makes NESTED roots (the
			// compile directory and the `-cp` entries under it) cost a directory scan and
			// nothing more.
			walkDir(dir, into, 0, memo);
			return;
		}
		if (!memoise && walks != null) {
			// One walk per directory for every configuration a caller fingerprints at once
			// (`OracleRunMemo.fingerprints`): a project's builds share its root, and walking it
			// once per build was a visible share of a `--fix` run. The union is the same —
			// a file a nested root shares with its enclosing one hashes the same either way.
			final walked: Map<String, String> = walks[dir] ?? [];
			if (!walks.exists(dir)) {
				walkDir(dir, walked, 0, memo);
				walks[dir] = walked;
			}
			for (path => hash in walked) if (!into.exists(path)) into[path] = hash;
			return;
		}
		for (path => hash in memoDir(dir)) into[path] = hash;
	}

	/** `collectDir` behind the per-process memo. */
	private static function memoDir(dir: String): Map<String, String> {
		final memo: Null<Map<String, String>> = dirMemo[dir];
		if (memo != null) return memo;
		final collected: Map<String, String> = collectDir(dir);
		dirMemo[dir] = collected;
		return collected;
	}

	/**
	 * Every `.hx` under `dir`, as absolute normalised path to content hash.
	 * An unreadable directory contributes nothing rather than failing the key.
	 */
	private static function collectDir(dir: String): Map<String, String> {
		final collected: Map<String, String> = [];
		walkDir(dir, collected, 0, null);
		return collected;
	}

	/**
	 * The recursive half of `collectDir`: dot-prefixed entries are skipped (which keeps `.git`
	 * out), depth is capped so a symlink loop terminates, unreadable entries are skipped.
	 */
	private static function walkDir(dir: String, into: Map<String, String>, depth: Int, memo: Null<Map<String, String>>): Void {
		if (depth > MAX_DIR_DEPTH) return;
		final entries: Null<Array<String>> = try sys.FileSystem.readDirectory(dir) catch (_exception: haxe.Exception) null;
		if (entries == null) return;
		for (entry in entries) if (!entry.startsWith('.')) {
			final full: String = Path.normalize(Path.join([dir, entry]));
			if (isDirectory(full)) {
				walkDir(full, into, depth + 1, memo);
			} else if (full.endsWith('.hx') && !into.exists(full)) {
				final held: Null<String> = memo?.get(full);
				final text: Null<String> = held == null ? readText(full) : null;
				final hash: Null<String> = held ?? (text == null ? null : ContentHash.md5(text));
				if (hash != null) {
					into[full] = hash;
					memo?.set(full, hash);
				}
			}
		}
	}

	/** The compiler probe behind its per-process memo, keyed by compile root plus library set — the two things it actually depends on. */
	private static function compilerProbe(root: String, libs: Array<String>): CompilerProbe {
		final key: String = '$root\n${libs.join(' ')}';
		final memo: Null<CompilerProbe> = probeMemo[key];
		if (memo != null) return memo;
		final probe: CompilerProbe = runCompilerProbe(root, libs);
		probeMemo[key] = probe;
		return probe;
	}

	/**
	 * Ask the compiler to name its own classpath and defines: `haxe -v <-lib …>
	 * --interp` from the compile root. No `-main`, so nothing runs and the spawn is cheap.
	 * Deliberately NOT routed through `CompilerOracle`, whose `invocations` counter is a
	 * pure spawn counter for `haxe <hxml> --no-output` and is asserted on by the
	 * no-key gate tests.
	 *
	 * Status 0 AND both lines present, or the probe is not believed. The native `sys`
	 * branch cannot set a working directory (`sys.io.Process` has none), so it runs in
	 * the process CWD — the same limitation `CompilerOracle` documents, and it only
	 * matters for a project with a local `.haxelib`.
	 */
	private static function runCompilerProbe(root: String, libs: Array<String>): CompilerProbe {
		final failed: CompilerProbe = { ok: false, dirs: [], defines: '' };
		final args: Array<String> = ['-v'];
		for (lib in libs) {
			args.push('-lib');
			args.push(lib);
		}
		args.push('--interp');
		// `Std` is a DOT PATH, not a flag: without something to type, `haxe -v --interp`
		// prints its usage screen and exits 0, so the two lines below would be absent and
		// every library-less project would silently lose its cache. `Std` is a std module
		// every target defines, it costs nothing to type, and it leaves the reported
		// classpath and defines byte-identical to a probe without it (verified).
		args.push('Std');
		final out: String = probeOutput(root, args);
		final defines: Null<String> = probeDefines(out);
		final dirs: Array<String> = probeDirs(out);
		return defines == null || dirs.length == 0 ? failed : { ok: true, dirs: dirs, defines: defines };
	}

	/**
	 * One `haxe` spawn for the probe through the shared `ProcessSpawn` seam; `''` for every
	 * launch failure, every overflow and every non-zero status, which `runCompilerProbe`
	 * then reads as "not believed".
	 */
	private static function probeOutput(root: String, args: Array<String>): String {
		final run: ProcessRun = ProcessSpawn.run(args, root, PROBE_BUFFER);
		return run.failure == '' && run.status == 0 ? run.out : '';
	}

	/**
	 * `path` resolved against the compile root when relative, normalised
	 * either way — the one spelling every key and memo is written in.
	 */
	private static function absolute(root: String, path: String): String {
		return Path.normalize(Path.isAbsolute(path) ? path : Path.join([root, path]));
	}

	/** Whether `path` exists, false for a filesystem that refuses to answer. */
	private static function fileExists(path: String): Bool {
		return try sys.FileSystem.exists(path) catch (_exception: haxe.Exception) false;
	}

	/** Whether `path` is a directory, false for an entry the filesystem refuses to stat. */
	private static function isDirectory(path: String): Bool {
		return try sys.FileSystem.isDirectory(path) catch (_exception: haxe.Exception) false;
	}

	/** `path`'s content, or null when it cannot be read — the caller decides what an unreadable file means. */
	private static function readText(path: String): Null<String> {
		return try sys.io.File.getContent(path) catch (_exception: haxe.Exception) null;
	}
	#end

}
