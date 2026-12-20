package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.LintConfig.OracleGenerate;
import anyparse.check.config.GenerateNeed;
import anyparse.check.config.GenerateSteps;
import anyparse.check.haxe.oracle.OracleCache.HxmlRefs;
import anyparse.check.haxe.oracle.OracleGenerationLock.Holder;
import anyparse.core.ContentHash;
import anyparse.core.FileHash;
import anyparse.grammar.json.JsonFormat;
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.SpawnJob;
import anyparse.query.ConfigFinder;
import anyparse.query.FileIdentity;
import anyparse.query.OracleProvider.PreparedOracles;
import haxe.Exception;
import haxe.io.Path;

using anyparse.util.Groups;

/** One `prepare` call's state: who holds the locks, until when it waits, and what it has refused and said, and what it saw. */
typedef GenerationRun = {

	var me: Holder;
	var deadline: Float;
	var failures: Map<String, String>;
	var notes: Array<String>;

	/** What this run last saw of each usable group, by key (`OracleGeneration.observe`). */
	var observed: Map<String, String>;

	/** Why each group this run regenerated while an input moved is no snapshot of the tree, by key. */
	var raced: Map<String, String>;

}

/**
 * A stale generation about to run: its group, why, and its explicit
 * and previously-recorded implicit inputs as hashed before the command.
 */
typedef StaleGroup = {
	var group: GenerationGroup;
	var why: String;
	var inputs: Array<FileHash>;
	var implicitBefore: Array<FileHash>;
}

/** The haxelib repository generations resolve libraries from, and each dev install in it as dev path to repository directory. */
typedef LibraryIndex = { var repo: Null<String>; var devs: Map<String, String>; }

/**
 * One generation `prepare` may run: the key it is shared by, its declaration, every hxml it serves with the directory
 * that hxml compiles from (`dirs`, paired by position), and the inputs its staleness is decided by (null: none, so it
 * regenerates every run).
 */
typedef GenerationGroup = {
	var key: String;
	var generate: OracleGenerate;
	var hxmls: Array<String>;
	var dirs: Array<String>;
	var inputs: Null<Array<String>>;
}

/**
 * The `compilerOracle` entries that say how to OBTAIN their hxml: each one's `generate` command is run to (re)create
 * the hxml before the configuration is used, so a project whose build tool writes the hxml (lime, a code generator)
 * declares the whole recipe in `apq.json` instead of a script every caller has to remember to run first.
 *
 * ## When a command runs
 *
 * Staleness is decided by CONTENT, never by a modification time (`OracleCache` records why). A generation is current
 * only while all of these hold:
 *
 *  - every hxml the command produces exists and hashes as it did right after the last generation;
 *  - the command string is the one that generation ran;
 *  - every `generateInputs` path hashes as it did BEFORE that generation started (a directory as its whole tree, a
 *    missing path as missing);
 *  - every implicit input (`implicitInputs`: included hxmls and the library state the hxml resolves to) hashes as it
 *    did right after it.
 *
 * An entry with no inputs cannot be shown current by anything, so its command runs once per `prepare` call — once per
 * `apq` run. The record lives in the project, at the root of the tree it guards (`stateDir`), is deleted before a stale command
 * starts and written only after it succeeded, so a generation killed half way is never read as current.
 *
 * ## Failure and concurrency
 *
 * A command that fails, times out, or leaves an hxml missing makes every configuration it serves UNAVAILABLE with its output
 * quoted; a stale hxml is never used in its place. So does a root where the generation state cannot be created (a read-only
 * checkout): without a record and a lock nothing proves an hxml current. Entries naming one command in one directory are ONE
 * generation over the union of their inputs; distinct commands run concurrently (`ProcessSpawn.runAll`), so two of them must not
 * write a common path (an hxml two commands claim is dropped when the config is read, `OracleDeclaration`). Each generation
 * is guarded across processes by a reader/writer lock: runs compiling a current tree share it and never wait for each other,
 * and only a regeneration takes it exclusively, after every other live reader is done (`holdShared`, `holdExclusive`).
 */
@:nullSafety(Strict) final class OracleGeneration {

	/** The per-project directory, directly under a generation's root, that holds hxq's generation state. */
	public static final STATE_DIR: String = '.apq';

	/** Files read (not answered from a memo) by `hashOf` in this process — tests read it to prove a file is read once per step. */
	public static var hashReads(default, null): Int = 0;

	/** Output buffer for one generate command, in bytes. */
	private static inline final BUFFER: Int = 64 * 1024 * 1024;

	/** How much of a failed command's output an unavailability reason quotes, from its END (where the error is). */
	private static inline final QUOTED_TAIL: Int = 4000;

	/** How long `prepare` waits for another run's generation lock by default, in ms. */
	private static inline final LOCK_WAIT: Int = 10 * 60 * 1000;

	/** How long one generate command may run before its whole process group is killed, in ms. */
	private static inline final GENERATE_TIMEOUT: Int = 30 * 60 * 1000;

	/** Recursion cap for a directory input and for the walk up to a library root. */
	private static inline final MAX_TREE_DEPTH: Int = 32;

	/** Cap on nested hxml includes `implicitInputs` follows. */
	private static inline final MAX_INCLUDE_DEPTH: Int = 8;

	/** How often `prepare` sends a group found stale under its compile hold back through regeneration. */
	private static inline final MAX_REJUDGE: Int = 3;

	/** The scheme tag in every record: bump it and every recorded generation is stale. */
	private static final FORMAT_TAG: String = 'apq-oracle-generate v2';

	/** What a missing file hashes as, so its appearance or disappearance is a change like any other. */
	private static final MISSING: String = 'missing';

	/**
	 * `oracles` made ready to use: every `generate` entry whose recorded generation is not current has its command run
	 * (the stale ones concurrently), a probed compile directory is probed again against the fresh hxml, and a failed
	 * generation marks its configurations `unavailable`. Entries without `generate` pass through untouched, in place.
	 * `notes` names each command that ran and why, for the caller to print.
	 *
	 * Each group is guarded by a reader/writer lock across `apq` processes (`OracleGenerationLock`), waiting at most
	 * `lockWaitMs` for it, in three phases. Every group is JUDGED under a momentary shared hold, nothing held across
	 * groups; the stale ones are REGENERATED under the exclusive hold (`regenerate`); then every usable group is SHARED
	 * for the compiles that follow — and looked at again under that hold, since another run may have wiped the tree after
	 * this one judged it (a generation it then failed, or was killed during). The question there is whether anything
	 * MOVED since this run observed the group (`observe`), not whether it is current: an entry with no inputs is never
	 * current, yet the generation this run just made is exactly what it compiles. A moved group goes back through
	 * regeneration, all shares dropped first, at most `MAX_REJUDGE` times, and is unavailable after that; one moved to
	 * the record of ANOTHER command is unavailable at once (`share`). Every wait follows ONE global order (`lockOrder`),
	 * so two runs cannot deadlock. The shared holds last until `release` or process exit. A hold that cannot be had —
	 * including state that cannot be created under a read-only root — makes that group's configurations unavailable.
	 */
	public static function prepare(oracles: Array<OracleConfig>, ?lockWaitMs: Int): PreparedOracles {
		final groups: Array<GenerationGroup> = groupsOf(oracles);
		final notes: Array<String> = [];
		if (groups.length == 0) return { oracles: oracles, notes: notes };
		final declaredWait: Null<Int> = Std.parseInt(Sys.getEnv('APQ_ORACLE_LOCK_WAIT') ?? '');
		final wait: Int = lockWaitMs ?? declaredWait ?? LOCK_WAIT;
		final run: GenerationRun = {
			me: OracleGenerationLock.holder(),
			deadline: Date.now().getTime() + wait,
			failures: [],
			notes: notes,
			observed: [],
			raced: []
		};
		#if nodejs
		js.Node.process.once('exit', () -> releaseGroups(groups, run.me));
		#end
		final judged: Array<GenerationGroup> = prerequisitesMet(run, rooted(run, hosted(run, groups)));
		// the lock wait is the budget for other runs' holds: a slow prerequisite check never spends it
		run.deadline = Date.now().getTime() + wait;
		final ordered: Array<GenerationGroup> = lockOrder(judged);
		final seen: Map<String, String> = [];
		var candidates: Array<GenerationGroup> = [];
		for (group in ordered) {
			final lock: String = lockDir(group);
			final blocked: Null<String> = hold(run, group, false);
			if (blocked != null)
				refuse(run, group, blocked)
			else if (staleness(group, seen) != null)
				candidates.push(group)
			else
				run.observed[group.key] = observe(group, seen);
			OracleGenerationLock.dropShared(lock, run.me);
		}
		// Every state directory the judging created ignores ITSELF — a `.gitignore` of `*`, the pytest / ruff / mypy
		// cache shape — so no project lists it in its own ignore file. Written only when missing; a failed write costs one
		// note per root, never the run.
		#if (sys || nodejs)
		final stateRoots: Array<String> = [];
		for (group in judged) addOnce(stateRoots, Path.directory(Path.directory(stateDir(group))));
		for (root in stateRoots) {
			final ignore: String = Path.join([root, '.gitignore']);
			if (sys.FileSystem.exists(root) && !sys.FileSystem.exists(ignore)) try
				sys.io.File.saveContent(ignore, '*\n')
			catch (exception: Exception)
				notes.push('could NOT write $ignore (${exception.message}) — list $STATE_DIR/ in the project\'s ignore file instead');
		}
		#end
		var attempts: Int = 0;
		while (true) {
			regenerate(run, candidates, groups);
			final moved: Array<GenerationGroup> = share(run, ordered);
			if (moved.length == 0) break;
			attempts++;
			if (attempts >= MAX_REJUDGE) {
				for (group in moved) {
					OracleGenerationLock.dropShared(lockDir(group), run.me);
					refuse(run, group, 'it went stale again $attempts time(s) while this run waited — another run keeps moving it');
				}
				break;
			}
			for (group in ordered) OracleGenerationLock.dropShared(lockDir(group), run.me);
			candidates = moved;
		}
		return { oracles: oracles.map(ready.bind(_, run)), notes: notes };
	}

	/** Why `group`'s recorded generation is not current, or null when it is. */
	public static function staleness(group: GenerationGroup, memo: Map<String, String>): Null<String> {
		#if (sys || nodejs)
		for (hxml in group.hxmls) if (!sys.FileSystem.exists(hxml)) return '$hxml is missing';
		// a directory hashes like any input, so a record could match one: it is never a current hxml
		for (hxml in group.hxmls) if (sys.FileSystem.isDirectory(hxml)) return '$hxml is a directory';
		final linked: Null<String> = group.generate.steps == null ? null : GenerateStepsRun.throughLink(group.generate.root, group.hxmls);
		if (linked != null) return linked;
		final inputs: Null<Array<String>> = group.inputs;
		if (inputs == null) return 'it declares no generateInputs, so it regenerates every run';
		final record: Null<GenerationRecord> = readRecord(recordFile(group));
		if (record == null) return 'no generation of it is recorded';
		if (record.format != FORMAT_TAG) return 'its generation was recorded by an older engine';
		if (record.command != group.generate.command) return 'its generate command changed';
		final recordedInputs: Array<FileHash> = record.inputs ?? [];
		for (input in inputs) if (hashIn(recordedInputs, input) != hashOf(input, memo)) return '$input changed';
		final recordedOutputs: Array<FileHash> = record.outputs ?? [];
		for (hxml in group.hxmls) if (hashIn(recordedOutputs, hxml) != hashOf(hxml, memo)) return '$hxml changed since it was generated';
		if (record.implicit != null) for (held in record.implicit) if (hashOf(held.path, memo) != held.hash) return '${held.path} changed';
		return null;
		#else
		return 'no filesystem on this target';
		#end
	}

	/**
	 * The generations `oracles` declare, one per distinct (directory, command), each listing every hxml it serves with
	 * the directory that hxml compiles from, and the UNION of the inputs its entries declare — or null when any of them
	 * declares none, since that entry asked to regenerate every run.
	 */
	public static function groupsOf(oracles: Array<OracleConfig>): Array<GenerationGroup> {
		final groups: Array<GenerationGroup> = [];
		for (oracle in oracles) {
			final declared: Null<OracleGenerate> = oracle.generate;
			if (declared == null) continue;
			// re-bound: strict null-safety does not carry a narrowed local into a structure literal
			final generate: OracleGenerate = declared;
			final key: String = keyOf(generate);
			final held: Null<GenerationGroup> = groups.find(g -> g.key == key);
			if (held == null) {
				groups.push({
					key: key,
					generate: generate,
					hxmls: [oracle.hxml],
					dirs: [oracle.dir ?? generate.root],
					inputs: generate.inputs?.copy()
				});
				continue;
			}
			if (!held.hxmls.contains(oracle.hxml)) {
				held.hxmls.push(oracle.hxml);
				held.dirs.push(oracle.dir ?? generate.root);
			}
			final mine: Null<Array<String>> = generate.inputs;
			final theirs: Null<Array<String>> = held.inputs;
			held.inputs = mine == null || theirs == null ? null : theirs.concat([ for (input in mine) if (!theirs.contains(input)) input ]);
		}
		return groups;
	}

	/** Where `group`'s generation record lives: `record.json` in its state directory (`stateDir`). */
	public static function recordFile(group: GenerationGroup): String {
		return Path.join([stateDir(group), 'record.json']);
	}

	/**
	 * The files the hxmls `group` just generated depend on without the entry declaring them: every hxml they include,
	 * and for every classpath OUTSIDE the generation's directory the library that holds it — its `haxelib.json`,
	 * `include.xml` and `templates/haxe` (the code templates a build-tool library renders the generated sources from) at
	 * the nearest ancestor carrying a `haxelib.json`, and the haxelib repository's `.current` / `.dev` for it, as for
	 * every `-lib` the hxml names. A library switched to another version or dev path therefore makes the generation
	 * stale, without the project listing machine paths. The repository directory is found from the PATH (`libraries`),
	 * never from the name a `haxelib.json` declares, which need not match it. Generic over build tools: it reads only
	 * the hxml and the haxelib repository layout.
	 */
	public static function implicitInputs(group: GenerationGroup, libraries: LibraryIndex): Array<String> {
		final paths: Array<String> = [];
		#if (sys || nodejs)
		final root: String = absolute(Sys.getCwd(), group.generate.root);
		final names: Array<String> = [];
		for (i => hxml in group.hxmls) collectHxml(hxml, absolute(root, group.dirs[i]), root, paths, names, libraries, 0);
		final repo: Null<String> = libraries.repo;
		if (repo != null) for (name in names) {
			final lower: String = Path.join([repo, name.toLowerCase().replace('.', ',')]);
			final dir: String = sys.FileSystem.exists(lower) ? lower : Path.join([repo, name.replace('.', ',')]);
			for (marker in ['.current', '.dev']) addOnce(paths, Path.join([dir, marker]));
		}
		#end
		return paths;
	}

	/** The directory that holds `group`'s generation lock, in its state directory beside its record. */
	public static function lockDir(group: GenerationGroup): String {
		return Path.join([stateDir(group), 'lock']);
	}

	/**
	 * The directory holding `group`'s record, lock and epoch: `<project root>/.apq/oracle-generate/<md5>/`, keyed by the
	 * TREE the generation writes — the real paths of its hxmls — and by nothing about the config or process asking. Every
	 * config over that tree (a nested `apq.json` naming the same hxml included) therefore meets the same lock and the
	 * same record, whatever its `TMPDIR` or engine version (a record's own `format` answers the version). The project root is
	 * the nearest directory at or above the DECLARING config's directory holding a project marker (`ConfigFinder.projectRoot`),
	 * else that directory itself: never a walk from the hxml, which could stop at a marker the generation writes into the tree
	 * it deletes, or climb past a top-level hxml's own project into an enclosing one. Nothing in it is `.hx`, so no scan of
	 * the project reads it, and a directory input never hashes it (`listTree`); it keeps ITSELF out of version control
	 * (`prepare` writes a `.gitignore` of `*` into it), so a project lists nothing in its own ignore file.
	 */
	public static function stateDir(group: GenerationGroup): String {
		#if (sys || nodejs)
		final hxmls: Array<String> = group.hxmls.map(FileIdentity.realPath);
		hxmls.sort(anyparse.util.Compare.compareString);
		final declaring: String = FileIdentity.realPath(absolute(Sys.getCwd(), group.generate.root));
		final home: String = ConfigFinder.projectRoot(declaring) ?? declaring;
		return Path.join([home, STATE_DIR, 'oracle-generate', ContentHash.md5(hxmls.join('\n'))]);
		#else
		return '';
		#end
	}

	/**
	 * Drop this process's holds on the generations `oracles` declare, once its compiles of them are done. Idempotent;
	 * process exit does the same for a caller that never gets here.
	 */
	public static function release(oracles: Array<OracleConfig>): Void {
		releaseGroups(groupsOf(oracles), OracleGenerationLock.holder());
	}

	/**
	 * `groups` in the ONE order every wait follows: by lock directory, the identity two runs actually contend on (two
	 * declarations of one tree share it, whatever their commands).
	 */
	public static function lockOrder(groups: Array<GenerationGroup>): Array<GenerationGroup> {
		final ordered: Array<GenerationGroup> = groups.copy();
		ordered.sort((a, b) -> Reflect.compare(lockDir(a), lockDir(b)));
		return ordered;
	}

	/**
	 * Where `group`'s epoch lives: a nonce every regeneration writes before its command starts, successful or not. Part of
	 * what `observe` sees, so a generation by any run moves the snapshot even when the record and the hxml end up as they
	 * were — a failed one leaves no record to compare, and the tree it half rewrote is more than the hxml.
	 */
	public static function epochFile(group: GenerationGroup): String {
		return Path.join([stateDir(group), 'epoch']);
	}

	/** The generation a declaration belongs to: its directory and its command. */
	private static inline function keyOf(generate: OracleGenerate): String {
		return '${generate.root}\n${generate.command}';
	}

	/** `oracle` as it may be used after `run`'s generations: unavailable, re-probed, or untouched — and marked when it raced. */
	private static function ready(oracle: OracleConfig, run: GenerationRun): OracleConfig {
		final generate: Null<OracleGenerate> = oracle.generate;
		if (generate == null) return oracle;
		final failure: Null<String> = run.failures[keyOf(generate)];
		final dir: Null<String> = generate.probeDir && failure == null
			? OracleDeclaration.compileDir(oracle.hxml, generate.root) : oracle.dir;
		final out: OracleConfig = {
			hxml: oracle.hxml,
			dir: dir,
			defines: oracle.defines,
			generate: generate
		};
		if (failure != null) out.unavailable = failure;
		final raced: Null<String> = run.raced[keyOf(generate)];
		if (raced != null && failure == null) out.raced = raced;
		return out;
	}

	/** Why `run` of `group`'s command is not a usable generation, or null when it is. */
	private static function failureOf(group: GenerationGroup, run: ProcessRun): Null<String> {
		final output: String = quoted('${run.out}\n${run.err}'.trim());
		final command: String = group.generate.command;
		if (run.failure != '') return '${run.failure}$output';
		if (run.status != 0) return '`$command` exited ${run.status}$output';
		#if (sys || nodejs)
		final linked: Null<String> = group.generate.steps == null ? null : GenerateStepsRun.throughLink(group.generate.root, group.hxmls);
		if (linked != null) return '`$command` left an hxml apq may not take: $linked$output';
		for (hxml in group.hxmls) if (!sys.FileSystem.exists(hxml) || sys.FileSystem.isDirectory(hxml))
			return '`$command` succeeded but wrote no $hxml$output';
		#end
		return null;
	}

	/** `output` as the tail of a reason: empty for none, else its last `QUOTED_TAIL` characters after a colon. */
	private static function quoted(output: String): String {
		return output == '' ? '' : ':\n' + (output.length > QUOTED_TAIL ? '...${output.substr(output.length - QUOTED_TAIL)}' : output);
	}

	/** The hash `hashes` records for `path`, or null when it records none. */
	private static function hashIn(hashes: Array<FileHash>, path: String): Null<String> {
		final held: Null<FileHash> = hashes.find(h -> h.path == path);
		return held?.hash;
	}

	/**
	 * Record `group`'s generation as current: its command, its explicit inputs as hashed BEFORE the command ran, every
	 * hxml as the command left it, and the `implicit` inputs read off those hxmls.
	 */
	private static function writeRecord(
		group: GenerationGroup, inputs: Array<FileHash>, implicit: Array<FileHash>, memo: Map<String, String>
	): Void {
		#if (sys || nodejs)
		final record: GenerationRecord = {
			format: FORMAT_TAG,
			command: group.generate.command,
			inputs: inputs,
			outputs: hashAll(group.hxmls, memo),
			implicit: implicit
		};
		try {
			sys.FileSystem.createDirectory(stateDir(group));
			sys.io.File.saveContent(recordFile(group), GenerationRecordWriter.write(record, JsonFormat.instance.compactWriteOptions));
		} catch (exception: haxe.Exception) { // noqa: swallowed-exception
			// an unwritable record costs the next run a regeneration, never a wrong answer
		}
		#end
	}

	/** Forget `group`'s generation, so a failed one is retried rather than read as current. */
	private static function deleteRecord(group: GenerationGroup): Void {
		#if (sys || nodejs)
		final path: String = recordFile(group);
		try if (sys.FileSystem.exists(path)) sys.FileSystem.deleteFile(path) catch (exception: haxe.Exception) {
			// a record that cannot be deleted still names a missing or changed hxml, which is stale
		}
		#end
	}

	/** Every path of `paths` with its content hash, through `memo`. */
	private static function hashAll(paths: Array<String>, memo: Map<String, String>): Array<FileHash> {
		return #if (sys || nodejs) paths.map(path -> { path: path, hash: hashOf(path, memo) }) #else [] #end;
	}

	/** Drop `me`'s shared and exclusive holds on every group of `groups`. */
	private static function releaseGroups(groups: Array<GenerationGroup>, me: Holder): Void {
		for (group in groups) {
			OracleGenerationLock.dropShared(lockDir(group), me);
			OracleGenerationLock.dropExclusive(lockDir(group), me);
		}
	}

	/**
	 * Record the successful generation `s`: an implicit input seen before the command keeps its pre-run hash, a new one
	 * gets its hash now, and a generation during which a previously-recorded implicit input MOVED is not recorded at all.
	 * Answers the clause the generation's note ends with — empty when it was recorded from inputs that held still. An
	 * explicit input that moved while the command ran is recorded as it was before, so the next run regenerates; this
	 * run uses the generation as its snapshot of the tree.
	 */
	private static function record(s: StaleGroup, libraries: LibraryIndex): String {
		final after: Map<String, String> = [];
		final moved: Null<FileHash> = s.implicitBefore.find(held -> hashOf(held.path, after) != held.hash);
		final implicit: Array<FileHash> = implicitInputs(s.group, libraries)
			.map(path -> { path: path, hash: hashIn(s.implicitBefore, path) ?? hashOf(path, after) });
		if (moved != null) return ' — NOT recorded: ${moved.path} changed while it ran, so the next run regenerates';
		writeRecord(s.group, s.inputs, implicit, after);
		final raced: Null<FileHash> = s.inputs.find(held -> hashOf(held.path, after) != held.hash);
		return raced == null ? '' : ' — ${raced.path} changed while it ran, so the next run regenerates';
	}

	/**
	 * Whether `path` lies in the output tree of one of `group`'s hxmls — the directory the command wrote that hxml into
	 * — where an include (lime's iOS `Build.hxml`) is PRODUCED by the generation: hashed as the command left it, never
	 * read as an input that moved while the command ran. Anything else, the rest of the project included, is compared
	 * across the run.
	 */
	private static function isProduced(group: GenerationGroup, path: String): Bool {
		for (hxml in group.hxmls) {
			final tree: String = Path.directory(hxml);
			if (tree != '' && path.startsWith('$tree/')) return true;
		}
		return false;
	}

	/**
	 * `group`, held exclusively by `me`, readied to regenerate: staleness is decided again under the hold (another run
	 * may have regenerated it while this one waited — then the hold is dropped and null answered), its inputs and the
	 * implicit inputs its previous record named are hashed BEFORE the command, and that record is deleted so a
	 * generation killed half way leaves nothing that reads as current.
	 */
	private static function claim(run: GenerationRun, group: GenerationGroup, fresh: Map<String, String>): Null<StaleGroup> {
		final judged: Null<String> = staleness(group, fresh);
		if (judged == null) {
			run.observed[group.key] = observe(group, fresh);
			OracleGenerationLock.dropExclusive(lockDir(group), run.me);
			return null;
		}
		final why: String = judged;
		final previous: Null<GenerationRecord> = readRecord(recordFile(group));
		final claimed: StaleGroup = {
			group: group,
			why: why,
			inputs: hashAll(group.inputs ?? [], fresh),
			implicitBefore: hashAll([ for (held in previous?.implicit ?? []) if (!isProduced(group, held.path)) held.path ], fresh)
		};
		deleteRecord(group);
		sys.io.File.saveContent(epochFile(group), '${run.me.pid} ${Date.now().getTime()} ${Math.random()}');
		return claimed;
	}

	/** Mark `group`'s configurations unavailable for `why`, with a note. */
	private static function refuse(run: GenerationRun, group: GenerationGroup, why: String): Void {
		run.failures[group.key] = why;
		run.notes.push('could NOT use ${group.hxmls.join(', ')}: $why');
	}

	/**
	 * Regenerate the stale `candidates` (in lock order): each is held exclusively and re-judged there (`claim`), the
	 * ones still stale run concurrently, each success is recorded, and every exclusive hold is dropped again.
	 */
	private static function regenerate(run: GenerationRun, candidates: Array<GenerationGroup>, groups: Array<GenerationGroup>): Void {
		final fresh: Map<String, String> = [];
		final claimed: Array<StaleGroup> = [];
		for (group in candidates) {
			final blocked: Null<String> = hold(run, group, true);
			if (blocked != null) {
				refuse(run, group, blocked);
			} else {
				final stale: Null<StaleGroup> = claim(run, group, fresh);
				if (stale != null) claimed.push(stale);
			}
		}
		final stale: Array<StaleGroup> = [ for (s in claimed) if (cleared(run, s)) s ];
		if (stale.length == 0) return;
		final runs: Array<ProcessRun> = ProcessSpawn.runAll(
			stale.map(s -> GenerateStepsRun.job(s.group.generate, GENERATE_TIMEOUT, OracleGenerationLock.jobFile(lockDir(s.group)))),
			BUFFER, ProcessSpawn.parallelism()
		);
		final libraries: LibraryIndex = libraryIndex(groups);
		final settled: Map<String, String> = [];
		for (i => s in stale) {
			final steps: Null<GenerateSteps> = s.group.generate.steps;
			final finished: Null<String> = steps == null || runs[i].failure != '' || runs[i].status != 0
				? null : GenerateStepsRun.after(steps, s.group.generate.root);
			final failure: Null<String> = finished ?? failureOf(s.group, runs[i]);
			if (failure == null) {
				final clause: String = record(s, libraries);
				run.notes.push('regenerated ${s.group.hxmls.join(', ')} (${s.why})$clause');
				if (clause == '')
					run.raced.remove(s.group.key)
				else
					run.raced[s.group.key] = 'this run regenerated it while an input moved$clause';
				run.observed[s.group.key] = observe(s.group, settled);
			} else {
				run.failures[s.group.key] = 'its generate command failed — $failure';
				run.notes.push('could NOT regenerate ${s.group.hxmls.join(', ')} (${s.why}): $failure');
			}
			OracleGenerationLock.dropExclusive(lockDir(s.group), run.me);
		}
	}

	/**
	 * Take the shared hold on every usable group of `ordered`, in order, and look at each again under it: answers the
	 * groups that MOVED since this run observed them (`observe`) — a tree another run wiped or regenerated meanwhile —
	 * which `prepare` sends back through regeneration. Moved to a record of a DIFFERENT command, a group is refused at
	 * once instead: another configuration regenerates the same tree, and every retry would only hand it back.
	 */
	private static function share(run: GenerationRun, ordered: Array<GenerationGroup>): Array<GenerationGroup> {
		final judged: Map<String, String> = [];
		final moved: Array<GenerationGroup> = [];
		for (group in ordered) if (!run.failures.exists(group.key)) {
			final blocked: Null<String> = hold(run, group, false);
			if (blocked != null) {
				refuse(run, group, blocked);
				continue;
			}
			final seen: Null<String> = run.observed[group.key];
			if (seen == null) throw new Exception('${group.hxmls.join(', ')} reached its compile hold unobserved');
			if (observe(group, judged) == seen) continue;
			final record: Null<GenerationRecord> = #if (sys || nodejs) readRecord(recordFile(group)) #else null #end;
			final rival: Null<String> = record?.format == FORMAT_TAG && record?.command != group.generate.command ? record?.command : null;
			if (rival == null) {
				moved.push(group);
			} else {
				OracleGenerationLock.dropShared(lockDir(group), run.me);
				refuse(run, group, 'another config regenerates this tree with a different command (`$rival`)');
			}
		}
		return moved;
	}

	/**
	 * What this run sees of `group` right now, as one string: its record as written, and the hash of every hxml, every
	 * explicit input and every implicit input that record names. Taken when the group is judged current or regenerated,
	 * and compared under the compile hold (`share`), which therefore asks "did anything move since THIS run looked" — not
	 * "is it current", which an entry with no inputs, or one whose command writes its own input, never is.
	 */
	private static function observe(group: GenerationGroup, memo: Map<String, String>): String {
		#if (sys || nodejs)
		final written: String = try sys.io.File.getContent(recordFile(group)) catch (exception: haxe.Exception) MISSING;
		final record: Null<GenerationRecord> = try GenerationRecordParser.parse(written) catch (exception: haxe.Exception) null;
		final paths: Array<String> = group.hxmls.concat(group.inputs ?? []).concat([ for (held in record?.implicit ?? []) held.path ]);
		final epoch: String = try sys.io.File.getContent(epochFile(group)) catch (exception: haxe.Exception) MISSING;
		return [epoch, written].concat(hashAll(paths, memo).map(hash -> '${hash.path} ${hash.hash}')).join('\n');
		#else
		return '';
		#end
	}

	/**
	 * Take `group`'s shared or exclusive hold for `run`: null when held, else why not. A generation root where the state
	 * cannot be created (a read-only checkout) is a reason too, never a crash: with no record and no lock nothing shows
	 * the hxml current, so its configurations are unavailable.
	 */
	private static function hold(run: GenerationRun, group: GenerationGroup, exclusive: Bool): Null<String> {
		final lock: String = lockDir(group);
		return try
			exclusive
				? OracleGenerationLock.holdExclusive(lock, run.me, run.deadline)
				: OracleGenerationLock.holdShared(lock, run.me, run.deadline)
		catch (exception: Exception)
			'cannot create its generation state under ${Path.directory(Path.directory(stateDir(group)))}: ${exception.message}';
	}

	/**
	 * The groups of `groups` whose generation can produce its target on this host; each declarative one whose `hosts`
	 * exclude it is unavailable, with a `skipped:` note, and is never judged, locked, generated nor compiled.
	 */
	private static function hosted(run: GenerationRun, groups: Array<GenerationGroup>): Array<GenerationGroup> {
		final host: String = GenerateStepsRun.host();
		final out: Array<GenerationGroup> = [];
		for (group in groups) {
			final steps: Null<GenerateSteps> = group.generate.steps;
			final refusal: Null<String> = steps == null ? null : GenerateStepsRun.hostRefusal(steps, host);
			if (refusal == null) {
				out.push(group);
				continue;
			}
			run.failures[group.key] = refusal;
			run.notes.push('skipped: ${group.hxmls.join(', ')} $refusal');
		}
		return out;
	}

	/**
	 * The groups of `groups` whose declared prerequisites all pass, each distinct check run once per `prepare` however many
	 * groups name it; a group lacking one is unavailable with a `skipped:` note naming what it needs and the check that said
	 * so, and is neither judged, generated nor compiled. Asked of a current generation as of a stale one: a machine's setup
	 * can go away while no declared input of the generation changes.
	 */
	private static function prerequisitesMet(run: GenerationRun, groups: Array<GenerationGroup>): Array<GenerationGroup> {
		final checks: Array<SpawnJob> = [];
		final identities: Array<Array<String>> = [];
		for (group in groups) {
			final root: String = group.generate.root;
			final steps: Null<GenerateSteps> = group.generate.steps;
			if (steps != null) for (need in steps.needs) if (checkIndex(identities, root, need) < 0) {
				identities.push([root].concat(need.run));
				checks.push(GenerateStepsRun.needJob(need, root, GENERATE_TIMEOUT));
			}
		}
		final answers: Array<ProcessRun> = checks.length == 0 ? [] : ProcessSpawn.runAll(checks, BUFFER, ProcessSpawn.parallelism());
		final out: Array<GenerationGroup> = [];
		for (group in groups) {
			final root: String = group.generate.root;
			final steps: Null<GenerateSteps> = group.generate.steps;
			var lacking: Null<String> = null;
			if (steps != null) for (need in steps.needs)
				lacking ??= GenerateStepsRun.unmet(need, answers[checkIndex(identities, root, need)]);
			if (lacking == null) {
				out.push(group);
				continue;
			}
			run.failures[group.key] = lacking;
			run.notes.push('skipped: ${group.hxmls.join(', ')} $lacking');
		}
		return out;
	}

	/** Whether `s` is ready for its command: a declarative group's tree is cleared first, and one that would not clear fails here. */
	private static function cleared(run: GenerationRun, s: StaleGroup): Bool {
		final steps: Null<GenerateSteps> = s.group.generate.steps;
		final blocked: Null<String> = steps == null ? null : GenerateStepsRun.before(steps, s.group.generate.root, s.group.hxmls);
		if (blocked == null) return true;
		run.failures[s.group.key] = 'its generate command failed — $blocked';
		run.notes.push('could NOT regenerate ${s.group.hxmls.join(', ')} (${s.why}): $blocked');
		OracleGenerationLock.dropExclusive(lockDir(s.group), run.me);
		return false;
	}

	/**
	 * Where among `identities` the check of `need` from `root` stands, or -1: an identity is the directory and then the
	 * program with its arguments, compared element by element so no two argument lists can ever pass for one.
	 */
	private static function checkIndex(identities: Array<Array<String>>, root: String, need: GenerateNeed): Int {
		final identity: Array<String> = [root].concat(need.run);
		for (i => known in identities)
			if (known.length == identity.length && [ for (j => arg in known) if (arg != identity[j]) j ].length == 0) return i;
		return -1;
	}

	/**
	 * The groups of `groups` whose config directory their steps may run from (`GenerateStepsRun.rootRefusal`). Any other is
	 * unavailable before its prerequisites are asked and its state is touched: that state is placed by the directory's
	 * normalized spelling, so it belongs to another project.
	 */
	private static function rooted(run: GenerationRun, groups: Array<GenerationGroup>): Array<GenerationGroup> {
		final out: Array<GenerationGroup> = [];
		for (group in groups) {
			final refusal: Null<String> = group.generate.steps == null ? null : GenerateStepsRun.rootRefusal(group.generate.root);
			if (refusal == null)
				out.push(group)
			else
				refuse(run, group, refusal);
		}
		return out;
	}

	#if (sys || nodejs)
	/** The record at `path`, or null when there is none or it does not have a record's shape. */
	private static function readRecord(path: String): Null<GenerationRecord> {
		if (!sys.FileSystem.exists(path)) return null;
		return try GenerationRecordParser.parse(sys.io.File.getContent(path)) catch (exception: haxe.Exception) null;
	}

	/**
	 * The content hash of `path`: a file's bytes; a directory's recursive listing with every file's own hash, so an
	 * added, removed, renamed or edited file under it is a change; `MISSING` when it does not exist or cannot be read.
	 * Answered from `memo` when it already holds `path`, and recorded there — one `prepare` step reads each file once,
	 * however many groups name it. Content only: a memo lives for one step and never stands in for a later read.
	 */
	private static function hashOf(path: String, memo: Map<String, String>): String {
		final held: Null<String> = memo[path];
		if (held != null) return held;
		final hash: String = if (!sys.FileSystem.exists(path)) MISSING else if (sys.FileSystem.isDirectory(path)) {
			final lines: Array<String> = [];
			listTree(path, '', lines, 0, memo);
			lines.sort(anyparse.util.Compare.compareString);
			ContentHash.md5('dir\n${lines.join('\n')}');
		} else {
			hashReads++;
			try
				ContentHash.md5Bytes(sys.io.File.getBytes(path))
			catch (exception: haxe.Exception)
				MISSING;
		};
		memo[path] = hash;
		return hash;
	}

	/** One `relative-path hash` line per file under `dir`, recursing at most `MAX_TREE_DEPTH` levels so a symlink loop ends. */
	private static function listTree(dir: String, relative: String, into: Array<String>, depth: Int, memo: Map<String, String>): Void {
		if (depth > MAX_TREE_DEPTH) return;
		final entries: Array<String> = try sys.FileSystem.readDirectory(dir) catch (exception: haxe.Exception) [];
		// hxq's own generation state is never an input: every generation writes it
		for (entry in entries) if (entry != STATE_DIR) {
			final full: String = Path.join([dir, entry]);
			final rel: String = relative == '' ? entry : '$relative/$entry';
			if (sys.FileSystem.isDirectory(full))
				listTree(full, rel, into, depth + 1, memo);
			else
				into.push('$rel ${hashOf(full, memo)}');
		}
	}

	/** Fold one hxml's includes, library classpaths and `-lib` names into the accumulators — see `implicitInputs`. */
	private static function collectHxml(
		hxml: String, cwd: String, root: String, paths: Array<String>, names: Array<String>, libraries: LibraryIndex, depth: Int
	): Void {
		if (depth > MAX_INCLUDE_DEPTH) return;
		final text: Null<String> = try sys.io.File.getContent(hxml) catch (exception: haxe.Exception) null;
		if (text == null) return;
		final refs: HxmlRefs = OracleCache.hxmlRefs(text);
		for (include in refs.includes) {
			final path: String = absolute(cwd, include);
			if (paths.contains(path)) continue;
			paths.push(path);
			collectHxml(path, cwd, root, paths, names, libraries, depth + 1);
		}
		names.pushAllUnique(refs.libs);
		for (classPath in refs.classPaths) {
			final dir: String = absolute(cwd, classPath);
			if (dir == root || dir.startsWith('$root/')) continue;
			final library: Null<String> = libraryRoot(dir);
			if (library == null) continue;
			for (file in ['haxelib.json', 'include.xml', 'templates/haxe']) addOnce(paths, Path.join([library, file]));
			final installed: Null<String> = repositoryDir(libraries, library);
			if (installed != null) for (marker in ['.current', '.dev']) addOnce(paths, Path.join([installed, marker]));
		}
	}

	/**
	 * The haxelib repository directory `library` (a library root) is selected through: the directory directly under the
	 * repository for a versioned install, the one whose `.dev` points at it for a dev install, or — with no repository
	 * known — a parent carrying `.current`. Null when none applies.
	 */
	private static function repositoryDir(libraries: LibraryIndex, library: String): Null<String> {
		final repo: Null<String> = libraries.repo;
		if (repo != null && library.startsWith('$repo/')) return Path.join([repo, library.substr(repo.length + 1).split('/')[0]]);
		final dev: Null<String> = libraries.devs[library];
		if (repo != null && dev != null) return Path.join([repo, dev]);
		final parent: String = Path.directory(library);
		return sys.FileSystem.exists(Path.join([parent, '.current'])) ? parent : null;
	}

	/**
	 * The haxelib repository the generations in `groups` resolve libraries from (`haxelib config` in the first one's
	 * directory, which honours a local `.haxelib`) and every dev install in it, dev path to repository directory. Taken
	 * once per `prepare`.
	 */
	private static function libraryIndex(groups: Array<GenerationGroup>): LibraryIndex {
		final devs: Map<String, String> = [];
		final repo: Null<String> = groups.length == 0 ? null : haxelibRepository(absolute(Sys.getCwd(), groups[0].generate.root));
		if (repo != null) {
			final entries: Array<String> = try sys.FileSystem.readDirectory(repo) catch (exception: haxe.Exception) [];
			for (entry in entries) {
				final marker: String = Path.join([repo, entry, '.dev']);
				if (!sys.FileSystem.exists(marker)) continue;
				final target: Null<String> = try sys.io.File.getContent(marker).trim() catch (exception: haxe.Exception) null;
				if (target != null && target != '') devs[absolute(repo, target)] = entry;
			}
		}
		return { repo: repo, devs: devs };
	}

	/** The nearest ancestor of `dir` (itself included) holding a `haxelib.json`, or null within `MAX_TREE_DEPTH` levels. */
	private static function libraryRoot(dir: String): Null<String> {
		var current: String = dir;
		for (_ in 0...MAX_TREE_DEPTH) {
			if (sys.FileSystem.exists(Path.join([current, 'haxelib.json']))) return current;
			final parent: String = Path.directory(current);
			if (parent == '' || parent == current) return null;
			current = parent;
		}
		return null;
	}

	/** The haxelib repository `root` resolves libraries from (`haxelib config`, which honours a local `.haxelib`), or null. */
	private static function haxelibRepository(root: String): Null<String> {
		final runs: Array<ProcessRun> = ProcessSpawn.runAll([{ args: [], cwd: root, shell: 'haxelib config' }], BUFFER, 1);
		if (runs.length == 0 || runs[0].status != 0) return null;
		final repo: String = runs[0].out.trim();
		return repo == '' ? null : Path.removeTrailingSlashes(repo);
	}

	/** `path` resolved against `base` when relative, normalised, without a trailing slash. */
	private static function absolute(base: String, path: String): String {
		return Path.removeTrailingSlashes(Path.normalize(Path.isAbsolute(path) ? path : Path.join([base, path])));
	}

	private static inline function addOnce(paths: Array<String>, path: String): Void {
		paths.pushUnique(path);
	}
	#end

}
