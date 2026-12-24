package dev;

import anyparse.ds.Set;
import anyparse.util.Compare;
import dev.QueueFile.QueueLine;
import devkit.Args;
import devkit.Branches;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** Where one apply works: the external tree, the command run in it, the engine it runs, and where its logs and its backup go. */
typedef ApplyPlaces = {
	final target: String;
	final command: String;
	final engine: String;
	final logs: String;
	final backup: String;
}

/** The two limits of one run, in milliseconds: no byte on either output stream for `idle`, and `cap` from the start. */
typedef RunBounds = { final idle: Int; final cap: Int; }

/** How one mode ended: the exit status the workflow routes on, and the line `main` prints for whoever reads the step. */
typedef StepEnd = { final exit: SiblingExit; final said: String; }

/** What a queue line names for an apply: its places, or why it names none. */
enum LinePlaces {
	Fit(places: ApplyPlaces);
	Unfit(why: String);
}

/** How a mode of `dev sibling-apply` ended: the exit status the workflow routes on. */
enum abstract SiblingExit(Int) to Int {

	/** The step did what it says. */
	var Done = 0;

	/** The line, the tree or the backup does not allow the step, and nothing was written to the tree. */
	var Refused = 10;

	/** The command did not end by itself: the watchdog, the cap or a signal ended it. */
	var Killed = 11;

	/** The tree is restored after a killed run that was itself the retry: nothing runs again. */
	var GaveUp = 12;

	/** The report is missing, or lacks a section the parent relays. */
	var ReportShape = 13;

	/** The tree's HEAD moved during the apply, in a tree this project never commits to. */
	var HeadMoved = 14;

}

/**
 * `dev sibling-apply <prepare|run|restore|check> <ID>` — the one answer to "how is a writing anyparse command applied to an
 * external tree this project does not own": the whole tree but its `.git` is copied before anything runs, the command runs
 * in it under a wall cap and a no-output watchdog with its output and resource usage kept, a killed run is undone from the
 * copy, and nothing is ever committed in the tree. The queue line names the tree as its one absolute `touches:` entry and
 * the command as its `sweep:`; the `sibling-apply` workflow runs one mode per state.
 */
@:nullSafety(Strict) final class SiblingApply {

	/** The file of the logs that holds the tree's HEAD before the first run. */
	public static inline final HEAD: String = 'head.before';

	/** How many killed runs are restored and run again before the apply gives up. */
	public static inline final RETRIES: Int = 1;

	public static final USAGE: String =
		'usage: dev sibling-apply <prepare|run|restore|check> <ID> [--repo <dir>] [--queue <file>] [--idle <seconds>] [--cap <seconds>]';

	/** The sections the report must hold, each an exact line. */
	public static final SECTIONS: Array<String> = [
		'## Files changed',
		'## Fixes by rule',
		'## Time and memory',
		'## Failures',
		'## For the user'
	];

	/** The directory of the backup that holds the tree as it stood before the first run. */
	public static final TREE: String = 'tree';

	/** The file of the logs that lists what the last run changed against the backup. */
	public static final CHANGED: String = 'changed.txt';

	/** The file of the logs written when the runs gave up: the analysis reads the apply as an infrastructure failure. */
	public static final GAVE_UP: String = 'infrastructure.txt';

	/** The file of the logs the analysis delivers. */
	public static final REPORT: String = 'report.md';

	/** The directory of the logs where the logs of the line's earlier applies are kept, one `apply-<n>` each. */
	public static final EARLIER: String = 'earlier';

	private static inline final DEFAULT_IDLE_SECONDS: Int = 2700;
	private static inline final DEFAULT_CAP_SECONDS: Int = 14400;
	private static inline final MS_PER_SECOND: Int = 1000;

	/** A shell reports a child a signal ended as this plus the signal's number. */
	private static inline final SIGNALLED: Int = 128;

	/** The highest signal number a shell reports as `SIGNALLED` plus it; a status past it is the command's own. */
	private static inline final LAST_SIGNAL: Int = 31;

	private static final GIT: String = '.git';
	private static final MODES: Array<String> = ['prepare', 'run', 'restore', 'check'];

	/** The directory of the backup a copy fills before it becomes `TREE`. */
	private static final PARTIAL: String = 'tree.partial';

	/**
	 * The sweep runs in a shell of its own under an outer one that outlives it, so a signal that ends the sweep's last process
	 * reaches time(1) as the outer shell's exit status above `SIGNALLED`, not as time(1)'s own failure status.
	 */
	private static final KEEP_SIGNAL: String = 'sh -c "$$1"; exit $$?';

	/** The prefix of each `aside-<n>` of the backup: the half-applied tree a restore kept, one per restore. */
	private static final ASIDE: String = 'aside';

	/**
	 * The engine's oracle thread count: the lease's grant when there is one, else removed from the sweep's environment, so a
	 * value this process inherited never sizes the run.
	 */
	private static final ORACLE_THREADS: String = 'APQ_ORACLE_PARALLEL';

	public static function main(argv: Array<String>): Int {
		final end: StepEnd = step(argv);
		Sys.println(end.said);
		return end.exit;
	}

	/** The mode `argv` names, run on the line it names; the threads of a run are the pool lease's (`WF_THREADS`). */
	public static function step(argv: Array<String>): StepEnd {
		final args: Args = new Args(argv);
		final repo: String = Repo.resolve(args.option('--repo'));
		final queue: String = args.option('--queue') ?? Path.join([repo, LandSweep.QUEUE]);
		final bounds: RunBounds = {
			idle: seconds(args.option('--idle'), DEFAULT_IDLE_SECONDS) * MS_PER_SECOND,
			cap: seconds(args.option('--cap'), DEFAULT_CAP_SECONDS) * MS_PER_SECOND
		};
		final words: Array<String> = args.positionals(['<mode>', '<ID>']);
		final mode: String = words[0];
		if (!MODES.contains(mode)) throw new UsageError('unknown mode $mode');
		if (!FileSystem.exists(queue)) return refuse('no queue file $queue');
		final line: Null<QueueLine> = QueueFile.find(File.getContent(queue), words[1]);
		if (line == null) return refuse('no line ${words[1]} in $queue');
		return switch placesOf(line, repo) {
			case Unfit(why): refuse(why);
			case Fit(places):
				switch mode {
					case 'prepare': prepare(places);
					case 'run': run(places, bounds, Sys.getEnv('WF_THREADS'));
					case 'restore': restore(places);
					case _: check(places);
				}
		};
	}

	/** The places of `line`'s apply: its one absolute `touches:` entry is the tree, its `sweep:` the command. */
	public static function placesOf(line: QueueLine, repo: String): LinePlaces {
		final absolute: Array<String> = line.touches.filter(Path.isAbsolute);
		if (absolute.length != 1)
			return Unfit('line ${line.id} names ${absolute.length} absolute touches entries: the tree it applies to is exactly one');
		if (line.sweep.trim() == '') return Unfit('line ${line.id} has no sweep: command to apply');
		if (line.owner.trim() == '')
			return Unfit('line ${line.id} has no owner: naming its tree, so a second line on the same tree could run beside it');
		final keep: String = Path.join([repo, '.claude', 'backups']);
		return Fit({
			target: Path.removeTrailingSlashes(absolute[0]),
			command: line.sweep,
			engine: Path.join([repo, 'bin', 'apq.js']),
			logs: Path.join([keep, 'slice-logs', line.id]),
			backup: Path.join([keep, 'sibling-apply', line.id])
		});
	}

	/**
	 * Copies the tree but its `.git` into the backup and records its HEAD; refused for a tree that is not the root of a git
	 * tree with a commit, and for a backup or a kept aside tree that stands already. The copy lands under a partial name and
	 * becomes `TREE` only once it is whole, so a failed copy leaves no backup any later mode trusts. The logs of an earlier
	 * apply of the line move into `earlier/apply-<n>`. `said` is the tree's path alone, for the workflow to keep.
	 */
	public static function prepare(places: ApplyPlaces): StepEnd {
		final target: String = places.target;
		if (!FileSystem.exists(target) || !FileSystem.isDirectory(target)) return refuse('$target is not a directory');
		final top: Result = cmd('git -C $target rev-parse --show-toplevel').run();
		if (!top.ok || FileSystem.fullPath(top.out.trim()) != FileSystem.fullPath(target))
			return refuse('$target is not the root of a git tree');
		final tree: String = Path.join([places.backup, TREE]);
		final aside: String = Path.join([places.backup, '$ASIDE-1']);
		if (FileSystem.exists(tree) || FileSystem.exists(aside))
			return refuse(
				'a backup of an earlier apply stands in ${places.backup}: restore from its $TREE, then move that whole directory away'
				+ ' or remove it, so the restores of a new apply count from none'
			);
		final head: Result = cmd('git -C $target rev-parse HEAD').run();
		if (!head.ok) return refuse('$target has no HEAD: ${head.firstError()}');
		setAside(places.logs);
		final partial: String = Path.join([places.backup, PARTIAL]);
		final copy: Result = mirror(target, partial).run();
		if (!copy.ok) return refuse('the copy of $target into $partial failed, so no backup stands: ${copy.firstError()}');
		File.saveContent(Path.join([places.logs, HEAD]), head.out);
		FileSystem.rename(partial, tree);
		return { exit: Done, said: target };
	}

	/**
	 * Runs the command in the tree under `bounds` and keeps its output, its resource usage and what it changed in a fresh
	 * `run-<n>` directory of the logs. The command's own exit status is a reading for the analysis, never a failure here:
	 * only a run that did not end by itself (the watchdog, the cap or a signal ended it) answers `Killed`.
	 */
	public static function run(places: ApplyPlaces, bounds: RunBounds, threads: Null<String>): StepEnd {
		final tree: String = Path.join([places.backup, TREE]);
		if (!FileSystem.exists(tree)) return refuse('no backup of ${places.target} at $tree: a run never starts unbacked');
		final dir: String = Path.join([places.logs, 'run-${fresh(places.logs, 'run')}']);
		final plain: Command = Command.of(['sh', '-c', KEEP_SIGNAL, 'sibling-apply', places.command])
			.at(places.target)
			.env('APQ_TIMINGS', '1')
			.env('APQ_BIN', places.engine);
		final sized: Command = threads == null || threads == ''
			? plain.under(['env', '-u', ORACLE_THREADS])
			: plain.env(ORACLE_THREADS, threads);
		final command: Command = sized.watched(bounds.idle, Path.join([dir, 'progress'])).timeout(bounds.cap);
		final started: Float = Sys.time();
		final result: Result = Branches.metered(command, Path.join([dir, 'run'])).run();
		final wall: Int = Math.round(Sys.time() - started);
		File.saveContent(Path.join([dir, 'out.log']), result.out);
		File.saveContent(Path.join([dir, 'err.log']), result.err);
		final status: Null<Int> = result.status;
		final signalled: Bool = status != null && status > SIGNALLED && status <= SIGNALLED + LAST_SIGNAL;
		final killed: Bool = status == null || signalled;
		final end: String = if (status == null)
			'killed: ${result.failure == '' ? 'it gave no exit status and no cause' : result.failure}'
		else if (signalled)
			'killed: signal ${status - SIGNALLED}, exit $status'
		else
			'exit: $status';
		File.saveContent(Path.join([dir, 'run.txt']), [
			'command: ${places.command}',
			'tree: ${places.target}',
			'threads: ${threads ?? '-'}',
			end,
			'wall seconds: $wall',
			'idle limit seconds: ${Std.int(bounds.idle / MS_PER_SECOND)}',
			'cap seconds: ${Std.int(bounds.cap / MS_PER_SECOND)}'
		].join('\n')
		+ '\n');
		saveChanges(places, CHANGED);
		return { exit: killed ? Killed : Done, said: '$end after $wall s, logs in $dir' };
	}

	/**
	 * Keeps the half-applied tree aside in a fresh `aside-<n>` of the backup, then puts the backup back. The first `RETRIES`
	 * restores answer `Done` (run again); a later one writes `GAVE_UP` and answers `GaveUp`.
	 */
	public static function restore(places: ApplyPlaces): StepEnd {
		final tree: String = Path.join([places.backup, TREE]);
		if (!FileSystem.exists(tree)) return refuse('no backup of ${places.target} at $tree: nothing to restore from');
		final round: Int = fresh(places.backup, ASIDE);
		final aside: String = Path.join([places.backup, '$ASIDE-$round']);
		mirror(places.target, aside).check();
		saveChanges(places, 'aside-$round.txt');
		mirror(tree, places.target).check();
		if (round <= RETRIES)
			return {
				exit: Done,
				said: 'restored ${places.target} from $tree, the half-applied tree kept at $aside: the command runs once more'
			};
		File.saveContent(
			Path.join([places.logs, GAVE_UP]),
			'the command did not end by itself $round times; ${places.target} is restored from $tree'
			+ ' and each half-applied tree is kept under ${places.backup}\n'
		);
		return { exit: GaveUp, said: 'restored ${places.target} after the retry was killed too: no further run' };
	}

	/** Whether the report holds every section of `SECTIONS` and the tree's HEAD is the one `prepare` recorded. */
	public static function check(places: ApplyPlaces): StepEnd {
		final report: String = Path.join([places.logs, REPORT]);
		final lines: Array<String> = (FileSystem.exists(report) ? File.getContent(report) : '').split('\n').map(line -> line.trim());
		final missing: Array<String> = SECTIONS.filter(section -> !lines.contains(section));
		if (missing.length > 0) return { exit: ReportShape, said: 'REPORT SHAPE: $report lacks ${missing.join(', ')}' };
		final before: String = Path.join([places.logs, HEAD]);
		final target: String = places.target;
		final head: Result = cmd('git -C $target rev-parse HEAD').run();
		final recorded: String = FileSystem.exists(before) ? File.getContent(before).trim() : '';
		if (head.ok && head.out.trim() == recorded) return { exit: Done, said: 'report shape OK and HEAD of $target unchanged: $report' };
		final started: String = recorded == '' ? 'an unrecorded HEAD' : recorded;
		return { exit: HeadMoved, said: 'HEAD MOVED: $target is at ${head.out.trim()}, the apply started at $started' };
	}

	/**
	 * What `after` holds against `before`, one `changed|added|removed <path>` row per file or symlink, `.git` left out. A symlink is
	 * compared by its target and never followed, so a link that dangles, loops or leaves the tree is one entry like a file.
	 */
	public static function changes(before: String, after: String): Array<String> {
		final old: Array<String> = files(before);
		final now: Array<String> = files(after);
		final kept: Set<String> = new Set();
		for (path in old) kept.add(path);
		final present: Set<String> = new Set();
		for (path in now) present.add(path);
		final rows: Array<String> = [];
		for (path in old)
			if (!present.has(path))
				rows.push('removed $path')
			else if (!same(Path.join([before, path]), Path.join([after, path])))
				rows.push('changed $path');
		for (path in now) if (!kept.has(path)) rows.push('added $path');
		return rows;
	}

	/**
	 * Every file and symlink under `root` but its top `.git`, relative to it, sorted. A symlink is one entry and is never followed,
	 * so a link out of the tree, to its own directory or to nothing lists as itself. Not `TreeFiles`: it follows links, and the
	 * neko run script compiles it, where no lstat exists.
	 */
	private static function files(root: String): Array<String> {
		final found: Array<String> = [];
		collect(root, '', found);
		found.sort(Compare.compareString);
		return found;
	}

	private static function saveChanges(places: ApplyPlaces, name: String): Void {
		final rows: Array<String> = changes(Path.join([places.backup, TREE]), places.target);
		File.saveContent(Path.join([places.logs, name]), rows.map(row -> '$row\n').join(''));
	}

	/** `to` made the same as `from`, its missing directories made, the top `.git` of either left alone. */
	private static function mirror(from: String, to: String): Command {
		FileSystem.createDirectory(to);
		final source: String = Path.addTrailingSlash(from);
		final dest: String = Path.addTrailingSlash(to);
		return cmd('rsync -a --checksum --delete --exclude=/.git $source $dest');
	}

	/** The first `n` with no `<prefix>-<n>` under `dir`, its directory made. */
	private static function fresh(dir: String, prefix: String): Int {
		var n: Int = 1;
		while (FileSystem.exists(Path.join([dir, '$prefix-$n']))) n++;
		FileSystem.createDirectory(Path.join([dir, '$prefix-$n']));
		return n;
	}

	private static function seconds(value: Null<String>, fallback: Int): Int {
		if (value == null) return fallback;
		final parsed: Null<Int> = Std.parseInt(value);
		if (parsed == null || parsed <= 0 || Std.string(parsed) != value)
			throw new UsageError('a limit is a positive number of seconds, not $value');
		return parsed;
	}

	private static function refuse(why: String): StepEnd {
		return { exit: Refused, said: 'refused: $why' };
	}

	/**
	 * Moves whatever `logs` holds into a fresh `earlier/apply-<n>` of it,
	 * so a new apply starts from empty logs; makes `logs` when missing.
	 */
	private static function setAside(logs: String): Void {
		FileSystem.createDirectory(logs);
		final kept: Array<String> = FileSystem.readDirectory(logs).filter(name -> name != EARLIER);
		if (kept.length == 0) return;
		final earlier: String = Path.join([logs, EARLIER]);
		final aside: String = Path.join([earlier, 'apply-${fresh(earlier, 'apply')}']);
		for (name in kept) FileSystem.rename(Path.join([logs, name]), Path.join([aside, name]));
	}

	/** Whether two entries hold the same: two symlinks with one target, or two files with the same bytes. */
	private static function same(one: String, other: String): Bool {
		final oneLinks: Bool = js.node.Fs.lstatSync(one).isSymbolicLink();
		final otherLinks: Bool = js.node.Fs.lstatSync(other).isSymbolicLink();
		return oneLinks || otherLinks
			? oneLinks && otherLinks && js.node.Fs.readlinkSync(one) == js.node.Fs.readlinkSync(other)
			: File.getBytes(one).compare(File.getBytes(other)) == 0;
	}

	private static function collect(root: String, dir: String, found: Array<String>): Void {
		for (name in FileSystem.readDirectory(Path.join([root, dir]))) {
			final path: String = dir == '' ? name : '$dir/$name';
			if (path == GIT) continue;
			if (js.node.Fs.lstatSync(Path.join([root, path])).isDirectory())
				collect(root, path, found)
			else
				found.push(path);
		}
	}

}
