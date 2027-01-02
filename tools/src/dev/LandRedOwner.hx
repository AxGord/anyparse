package dev;

import dev.LandFmtRace.BatteryRow;
import dev.LandFmtRace.RedRow;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;

/** What a land reads of its red battery: a verdict line per red row, and the fix list when the branch owns every red row. */
typedef RedOwnership = {

	final lines: Array<String>;

	/** The fix list a fix round takes with no parent turn; null when a red row is main's or undecided, or none is red. */
	final fixes: Null<String>;

}

/** Who owns one red row: the branch with the files the row names, main, or neither for the reason given. */
enum RedOwner {
	BranchOwns(files: Array<String>);
	MainOwns;
	Undecided(why: String);
}

/**
 * The one answer to "is a red battery row of a land the branch's own, main's, or undecided". A row is the branch's when every file
 * it names (the `red files:` line of its section of the battery log) is one the branch changed since its merge base and the same
 * row passed in the base's snapshot; main's when that row was red in the base's snapshot too; undecided otherwise. A land whose
 * every red row is the branch's hands its fix list to a fix round with no parent turn.
 */
@:nullSafety(Strict) final class LandRedOwner {

	/** The prefix of the line a red battery row prints in its section, naming every file its failure is about. */
	public static final FILES_TAG: String = 'red files: ';

	/** The snapshot file beside `<key>-suite.txt` that keeps the table of the battery that made the snapshot. */
	public static final ROWS_SUFFIX: String = '-rows.txt';

	/** The file of a land's logs that holds the fix list of a land red only on rows the branch owns; absent otherwise. */
	public static final FIXES_FILE: String = 'red-owner-fixes.txt';

	/** The root the suite's test classes are named from: `a.b.CTest` is `test/a/b/CTest.hx`. */
	private static final TEST_ROOT: String = 'test';

	/** The line that names `files` as the whole of a red row's failure. */
	public static function filesLine(files: Array<String>): String {
		return FILES_TAG + files.join(' ');
	}

	/** The files of the test classes of the failing tests `failing` (`Class.method`), each once. */
	public static function testFiles(failing: Array<String>): Array<String> {
		return RedOnBase.classesOf(failing).map(cls -> '$TEST_ROOT/${cls.replace('.', '/')}.hx');
	}

	/**
	 * The files line, newline-ended, of a red suite whose failing tests are `failing`; empty when they are not the whole red
	 * (`whole`: a shard that did not finish, or any other reason no failing name carries), since a partial line reads as the branch's.
	 */
	public static function suiteFilesLine(failing: Array<String>, whole: Bool): String {
		return whole && failing.length > 0 ? '${filesLine(testFiles(failing))}\n' : '';
	}

	/**
	 * The files line, newline-ended, of the drifted files `fmt --list` printed (`listed`, one per line); empty when it names none
	 * or any line is not a file of the tree, since a partial line reads as the branch's.
	 */
	public static function listedFilesLine(listed: String): String {
		final lines: Array<String> = listed.split('\n').filter(line -> line != '');
		return lines.length > 0 && lines.foreach(LandFmtRace.isTreeFile) ? '${filesLine(lines)}\n' : '';
	}

	/** Keep `table`, the battery table of the commit `key`, in the snapshot `cache`. */
	public static function keepRows(cache: String, key: String, table: String): Void {
		File.saveContent(Path.join([cache, key + ROWS_SUFFIX]), '$table\n');
	}

	/** The owner of the red row `row` of the battery log `log`: `own` is what the branch changed, `base` the base's kept table. */
	public static function ownerOf(row: RedRow, log: String, own: Array<String>, base: Null<String>): RedOwner {
		final before: Null<BatteryRow> = base == null ? null : LandFmtRace.rows(base).find(kept -> kept.name == row.name);
		if (before != null && (before.label == LandFmtRace.FAILED || before.label == LandFmtRace.NOT_RUN)) return MainOwns;
		// the row's own re-run on the base outranks the kept table, which a quick battery filled from a subset of the suite
		if (row.why.contains(RedOnBase.NOTED_RED)) return MainOwns;
		final partly: Int = row.why.indexOf(RedOnBase.NOTED_PARTLY);
		if (partly >= 0) return Undecided(row.why.substr(partly));
		final files: Array<String> = named(log, row.name);
		if (files.length == 0) return Undecided('the row names no file');
		final foreign: Array<String> = files.filter(file -> !own.contains(file));
		return if (foreign.length > 0)
			Undecided('not in the branch\'s diff: ${foreign.join(' ')}')
		else if (base == null)
			Undecided('the base has no kept battery table')
		else if (before == null)
			Undecided('the base\'s kept table has no such row')
		else if (before.label == LandFmtRace.PASSED)
			BranchOwns(files)
		else
			Undecided('${before.label} on the base');
	}

	/** The verdicts of every red row of the battery log `log` at `path`; see `ownerOf` for `own` and `base`. */
	public static function judge(log: String, path: String, own: Array<String>, base: Null<String>): RedOwnership {
		final lines: Array<String> = [];
		final fixes: Array<String> = [];
		var owned: Bool = true;
		for (row in LandFmtRace.red(log)) switch ownerOf(row, log, own, base) {
			case BranchOwns(files):
				lines.push('red-owner branch ${row.name} files=${files.join(',')}');
				fixes.push('- ${row.name}: ${row.why} — files: ${files.join(' ')}');
			case MainOwns:
				owned = false;
				lines.push('red-owner main ${row.name}');
			case Undecided(why):
				owned = false;
				lines.push('red-owner unknown ${row.name} — $why');
		}
		final list: Null<String> = owned && fixes.length > 0
			? 'the land\'s battery is red only on rows the branch owns: each passed on the base, and every file it names is the '
				+ 'branch\'s own change. Fix the branch:\n${fixes.join('\n')}\nlog: $path (each row\'s section `=== <row> ===`)'
			: null;
		return { lines: lines, fixes: list };
	}

	/**
	 * `judge` of the battery log at `log` of a land of `branch` onto the commit `onto` of `repo`, against the base's kept table
	 * `rows` (null when the land compares with no base). Judges nothing when the log is unread.
	 */
	public static function read(repo: String, onto: String, branch: String, log: String, rows: Null<String>): RedOwnership {
		if (!FileSystem.exists(log)) return { lines: [], fixes: null };
		final base: Null<String> = rows != null && FileSystem.exists(rows) ? File.getContent(rows) : null;
		return judge(File.getContent(log), log, LandFmtRace.changedSince(repo, onto, branch, branch) ?? [], base);
	}

	/** The files the `red files:` lines of the section of the row `row` in `log` name, each once. */
	private static function named(log: String, row: String): Array<String> {
		final files: Array<String> = [];
		final header: String = '=== $row ===';
		var inside: Bool = false;
		for (line in log.split('\n')) {
			if (line.startsWith('=== ')) {
				inside = line.trim() == header;
				continue;
			}
			if (inside && line.startsWith(FILES_TAG))
				for (file in line.substr(FILES_TAG.length).split(' '))
					if (file != '' && !files.contains(file)) files.push(file);
		}
		return files;
	}

}
