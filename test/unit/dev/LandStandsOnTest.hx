package unit.dev;

import dev.Battery;
import dev.Land;
import dev.LandFmtRace;
import dev.LandFormat.FormatTools;
import dev.LandRedOwner;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using StringTools;

/** What a `dev land` run left behind. */
private typedef Landing = {

	var status: Int;
	var output: String;
	var builds: Int;

	/** The commit the landing was to stand on, its short name, and the one the base battery's tree was at. */
	var given: String;

	var short: String;
	var builtFrom: String;

	/** The snapshot key the landing's own battery was given as its base, or null when none ran. */
	var base: Null<String>;

	var brief: String;
	var fixes: String;

	/** Whether main moved. */
	var moved: Bool;

}

/** The repository a landing is made in. */
private typedef Setup = {

	/** The revision the landing stands on; main's HEAD when absent. */
	@:optional
	var onto: String;

	/** The files of each commit of the branch; one commit of `b.txt` when absent. */
	@:optional
	var side: Array<Map<String, String>>;

	/** The files of each commit main took after the branch point. */
	@:optional
	var onMain: Array<Map<String, String>>;

	/** Whether main's commits carry the slice's `Slice` trailer, as its landing makes them. */
	@:optional
	var trailed: Bool;

	/** Whether main's last commit is the branch's patch, taken by hand. */
	@:optional
	var picked: Bool;

	/** The file the landing's battery is red on in its `fmt` row; the battery is green when absent. */
	@:optional
	var red: String;

}

/**
 * `dev land` told to stand on a commit that is not main's head: its branch check, the base of its battery, the owners of a red
 * row and its merge brief all ask that commit. The rows of a slice gated elsewhere are in `LandCloudTest`.
 */
@:nullSafety(Strict) final class LandStandsOnTest extends Test {

	private static final BRANCH: String = 'batch/hxqb-S1';

	/** The file whose merge the stand-in driver leaves with one place to choose. */
	private static final DRIVEN: String = 'arms.json';

	/** A merge driver that leaves one place both sides changed, as `apq merge-file` reports it. */
	private static final CONFLICT: String = 'if (process.argv[2] === "merge-file") {
process.stderr.write("merge-conflict: $DRIVEN C.f (ours changed, theirs changed)\\n"); process.exitCode = 1; }
';

	/** A branch stacked on another carries two commits main lacks, and one the commit below it lacks. */
	@:pin('control')
	@:killer('M-LAND-SHAPE-ASKS-MAIN')
	public function testTheBranchIsCheckedAgainstTheGivenCommit(): Void {
		final stacked: Array<Map<String, String>> = [['b.txt' => 'b\n'], ['c.txt' => 'c\n']];
		final onMain: Landing = land({ side: stacked });
		Assert.stringContains('carries 2 commits', onMain.output);
		Assert.equals(0, onMain.builds);
		final run: Landing = land({ side: stacked, onto: '$BRANCH~1' });
		Assert.equals(1, run.builds, run.output);
		Assert.equals(1, run.status);
		Assert.isFalse(run.moved, 'main is not at the commit the candidate grew from');
	}

	@:pin('control')
	@:killer('M-LAND-LANDED-ASKS-MAIN')
	public function testAPatchMainTookAfterTheGivenCommitIsNotLandedThere(): Void {
		final onMain: Array<Map<String, String>> = [['c.txt' => 'c\n']];
		Assert.stringContains('is landed already', land({ onMain: onMain, picked: true }).output);
		final run: Landing = land({ onMain: onMain, picked: true, onto: 'HEAD~1' });
		Assert.isFalse(run.output.contains('is landed already'), run.output);
		Assert.equals(1, run.builds, run.output);
		Assert.isFalse(run.moved);
	}

	/** What landed is not always the branch's own patch: a merge or a layout rewrite on the way leaves the trailer alone to say so. */
	@:pin('control')
	@:killer('M-LAND-LANDED-BY-TRAILER-PASSES')
	public function testASliceThatLandedWithAnotherPatchIsLandedOnlyForACommitThatHoldsIt(): Void {
		final onMain: Array<Map<String, String>> = [['c.txt' => 'c\n']];
		final again: Landing = land({ onMain: onMain, trailed: true });
		Assert.stringContains('is landed already as ${again.short}', again.output);
		Assert.equals(0, again.builds);
		Assert.equals(1, land({ onMain: onMain, trailed: true, onto: 'HEAD~1' }).builds);
	}

	@:pin('control')
	@:killer('M-LAND-BASE-ASKS-MAIN', 'M-LAND-ONTO-NOT-HANDED')
	public function testTheBatteryComparesWithTheGivenCommit(): Void {
		final run: Landing = land({ onMain: [['c.txt' => 'c\n']], onto: 'HEAD~1' });
		Assert.equals(run.given, run.builtFrom, 'the snapshot is taken of the given commit');
		Assert.equals(run.given.substr(0, Battery.KEY_LENGTH), run.base);
	}

	@:pin('control')
	@:killer('M-LAND-FMT-RACE-ASKS-MAIN')
	public function testAFileMainChangedAfterTheGivenCommitIsNoRace(): Void {
		final onMain: Array<Map<String, String>> = [['src/X.hx' => 'x\n']];
		Assert.stringContains('\nfmt-race src/X.hx\n', land({ onMain: onMain, red: 'src/X.hx' }).output);
		final run: Landing = land({ onMain: onMain, red: 'src/X.hx', onto: 'HEAD~1' });
		Assert.isFalse(run.output.contains('fmt-race'), run.output);
		Assert.stringContains('red-owner unknown fmt', run.output);
	}

	/** What the commit below a stacked branch broke is not the branch's to fix. */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-ASKS-MAIN')
	public function testARedFileOfTheGivenCommitIsNotTheBranchs(): Void {
		final run: Landing = land({ side: [['src/X.hx' => 'x\n'], ['c.txt' => 'c\n']], red: 'src/X.hx', onto: '$BRANCH~1' });
		Assert.stringContains('red-owner unknown fmt — not in the branch\'s diff: src/X.hx', run.output);
		Assert.equals('', run.fixes);
	}

	@:pin('control')
	@:killer('M-LAND-BRIEF-ASKS-MAIN')
	public function testTheMergeBriefNamesTheGivenCommit(): Void {
		final run: Landing = land({ side: [[DRIVEN => 'side\n']], onMain: [[DRIVEN => 'main\n'], ['c.txt' => 'c\n']], onto: 'HEAD~1' });
		Assert.stringContains('# Merge brief: `$BRANCH` onto `${run.short}` ', run.brief);
	}

	/** The landing of the branch of `shape` in a scratch repository, its battery standing in. */
	private static function land(shape: Setup): Landing {
		return TempDir.with(dir -> {
			final repo: String = dir.file('repo');
			scaffold(repo, shape);
			final before: String = revision(repo, ['HEAD']);
			final given: String = revision(repo, [shape.onto ?? 'HEAD']);
			final key: String = given.substr(0, Battery.KEY_LENGTH);
			final cache: String = dir.file('cache');
			final logs: String = dir.file('logs');
			for (made in [cache, logs]) FileSystem.createDirectory(made);
			File.saveContent('$cache/$key${LandRedOwner.ROWS_SUFFIX}', 'fmt  passed      1.0s\n');
			final printed: Array<String> = [];
			var builds: Int = 0;
			var builtFrom: String = '';
			var base: Null<String> = null;
			final status: Int = Land.land({
				repo: repo,
				branch: BRANCH,
				onto: shape.onto,
				logs: logs,
				message: null,
				battery: {
					allowBlast: false,
					snapshot: false,
					allow: [],
					full: false,
					leased: null,
					cache: cache,
					every: Land.FULL_EVERY
				},
				compile: (tree, log, _) -> {
					builds++;
					return Passed;
				},
				format: idle(),
				exec: (words, tree, log) -> {
					final at: Int = words.indexOf('--repo');
					if (at >= 0) {
						builtFrom = revision(words[at + 1], ['HEAD']);
						File.saveContent('$cache/${builtFrom.substr(0, Battery.KEY_LENGTH)}-suite.txt', '1 2\n');
						return Passed;
					}
					base = words[words.indexOf('--base') + 1];
					final red: Null<String> = shape.red;
					if (red == null) return Passed;
					File.saveContent(log, redLog(red));
					return Failed('the battery is red');
				},
				merged: Land.mergedPaths,
				print: line -> printed.push(line)
			});
			{
				status: status,
				output: printed.join('\n'),
				builds: builds,
				given: given,
				short: revision(repo, ['--short', given]),
				builtFrom: builtFrom,
				base: base,
				brief: textOf('$logs/merge-brief.md'),
				fixes: textOf('$logs/${LandRedOwner.FIXES_FILE}'),
				moved: revision(repo, ['HEAD']) != before
			};
		});
	}

	/** `main` and the branch of `shape`, grown from one base commit. */
	private static function scaffold(repo: String, shape: Setup): Void {
		FileSystem.createDirectory(repo);
		git(repo, ['init', '-q', '-b', 'main']);
		commit(repo, 'base', [
			'.gitattributes' => '$DRIVEN merge=anyparse\n',
			DRIVEN => 'x\n',
			'bin/apq.js' => CONFLICT
		]);
		git(repo, ['checkout', '-q', '-b', BRANCH]);
		for (files in shape.side ?? [['b.txt' => 'b\n']]) commit(repo, 'side', files);
		git(repo, ['checkout', '-q', 'main']);
		if (shape.onMain != null) for (files in shape.onMain)
			commit(repo, shape.trailed == true ? 'landed\n\nSlice: S1' : 'main moved', files);
		if (shape.picked == true) git(repo, ['cherry-pick', BRANCH]);
	}

	private static function commit(repo: String, message: String, files: Map<String, String>): Void {
		for (path => text in files) {
			FileSystem.createDirectory(Path.directory('$repo/$path'));
			File.saveContent('$repo/$path', text);
		}
		git(repo, ['add', '.']);
		git(repo, ['commit', '-q', '-m', message]);
	}

	/** The log of a battery red on the `fmt` row alone, which lists `file`. */
	private static function redLog(file: String): String {
		return '=== fmt ===\n$file\n${LandRedOwner.filesLine([file])}\n\nfmt               FAILED      15.8s  ${LandFmtRace.LISTED}\n';
	}

	/** A writer that finds every file canonical already. */
	private static function idle(): FormatTools {
		return { rewrite: (tree, files) -> Passed, changes: (tree, base, files) -> '', settled: (tree, files) -> Passed };
	}

	private static function textOf(file: String): String {
		return FileSystem.exists(file) ? File.getContent(file) : '';
	}

	private static function revision(repo: String, words: Array<String>): String {
		return cmd('git -C $repo rev-parse $words').run().check().out.trim();
	}

	private static function git(repo: String, words: Array<String>): Void {
		cmd('git -c user.name=land -c user.email=land@example.com -c commit.gpgsign=false -C $repo $words').run().check();
	}

}
