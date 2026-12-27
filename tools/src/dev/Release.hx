package dev;

import anyparse.runtime.ParseError;
import dev.MainCommit.MainCommitLock;
import dev.ReleaseNotes.ReleaseTexts;
import dev.ReleaseRegistries.NpmPackage;
import dev.ReleaseRuns.ReleaseJob;
import dev.ReleaseRuns.ReleaseRun;
import dev.changelog.ReleaseHeading;
import dev.changelog.ReleaseLine;
import dev.changelog.ReleaseLineParser;
import dev.changelog.ReleaseTagParser;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.Exception;
import haxe.io.Path;
import sys.io.File;

using StringTools;

/** The options of one `dev release` call; each step names the ones it needs. */
typedef ReleaseOptions = {
	final text: Null<String>;
	final commit: Null<String>;
	final replace: Null<String>;
	final since: Null<String>;
	final move: Bool;
	final lock: MainCommitLock;
}

/**
 * `dev release <step> <version>` — the one answer to "where does the release of one version stand, and may its next step run".
 * Each step reads the world first and does nothing the world already shows, so a release is picked up by running it again. The
 * order of the steps, and the user's word before `tag`, are `.claude/workflows/release.yaml`'s.
 *
 * A step answers 0 when the next one may run and 1 with a line per reason, each saying what to do; `stand` answers `TAGGED`
 * when the tag is pushed, and `watch` answers `NO_RUN` when the pushed tag started nothing.
 */
@:nullSafety(Strict) final class Release {

	/** The exit of `stand` when the tag is on origin: what is left is to watch its run. */
	public static inline final TAGGED: Int = 10;

	/** The exit of `watch` when no run of the tag appeared. */
	public static inline final NO_RUN: Int = 3;

	public static final USAGE: String = 'usage: dev release line <queue id> | stand <version> | preflight <version> [--move] '
		+ '| changelog <version> --text <file> | push <version> | ready <version> --commit <sha> [--since <sha>] | tag <version> --commit '
		+ '<sha> [--replace <sha>|none] | watch <version> | rerun <version> | by-hand <version> | prove <version> [--repo <tree>]';

	/** What `ready` prints, and `tag --replace` takes, for a tag that is not on origin. */
	public static final NO_TAG: String = 'none';

	/** How often `watch` asks for the run. */
	private static inline final WATCH_EVERY_MS: Int = 20000;

	/** How many asks in a row may find no run, or fail, before `watch` gives up. */
	private static inline final WATCH_PATIENCE: Int = 30;

	/** How often and how many times a started run is asked for before it counts as not started. */
	private static inline final START_EVERY_MS: Int = 3000;

	private static inline final START_ASKS: Int = 40;
	private static final REMOTE: String = 'origin';
	private static final BRANCH: String = 'main';
	private static final SCRUB_LIST: String = 'ANYPARSE_SCRUB_LIST';

	/** What `git ls-remote` puts before the name of a tag, and after the one row that names an annotated tag's commit. */
	private static final TAG_REF: String = 'refs/tags/';

	private static final PEELED: String = '^{}';

	/** The one-time step only the owner of the npm package can do. */
	private static final TRUSTED_PUBLISHER: String = 'npm takes a publish only from a workflow its owner registered, and no version of '
		+ 'anyparse-cli came from one yet. Once, on https://www.npmjs.com/package/anyparse-cli/access, under Trusted Publisher, pick '
		+ 'GitHub Actions: user AxGord, repository anyparse, workflow release.yml, no environment, `npm publish` allowed. npm drops a '
		+ 'registration whose first publish does not follow within two days. If it is done and younger than that, there is nothing to do.';

	private final _world: ReleaseWorld;
	private final _version: String;

	/** The tag that releases the version. */
	private final _tag: String;

	private function new(world: ReleaseWorld, version: String) {
		_world = world;
		_version = version;
		_tag = 'v$version';
	}

	/** Whether the tag is pushed: `TAGGED` when it is, else 0, and the release starts at its first step. */
	private function stand(): Int {
		final tagged: Null<String> = tagCommit();
		if (tagged == null) {
			Sys.println('$_tag is not on $REMOTE');
			return 0;
		}
		Sys.println('$_tag is on $REMOTE at $tagged');
		return TAGGED;
	}

	/**
	 * Whether a release of the version may begin, `move` being a new place for a tag that published nothing. Prints the commit of
	 * the published main, whose CI the caller then waits for.
	 */
	private function preflight(move: Bool): Int {
		fetch();
		final tags: Map<String, String> = remoteTags();
		final npm: NpmPackage = ReleaseRegistries.npm(_world);
		final published: String = commitOf('$REMOTE/$BRANCH');
		final last: Null<String> = lastVersion([ for (tag in tags.keys()) if (tag != _tag) tag ]);
		final reasons: Array<String> = [];
		if (last != null && !LandLock.newer(LandLock.versionOf(_version), LandLock.versionOf(last)))
			reasons.push('$_version is not newer than $last, the last one released: pick a later version');
		if (npm.used.contains(_version))
			reasons.push('npm had ${ReleaseRegistries.NPM_PACKAGE}@$_version, and takes no version twice: pick a later version');
		if (ReleaseRegistries.haxelibHas(_world, _version)) reasons.push('haxelib has anyparse $_version: pick a later version');
		if (move) {
			if (tags[_tag] == published) reasons.push('$_tag stands at $REMOTE/$BRANCH already: land the fix and push it first');
		} else if (tags.exists(_tag)) {
			reasons.push('$_tag is on $REMOTE: start the release again, and it goes on from there');
		} else if (git(['tag', '--list', _tag]).check().lines().length > 0) {
			reasons.push('$_tag stands in this checkout and not on $REMOTE: `git tag -d $_tag`, then try again');
		}
		final all: Array<String> = reasons.concat(mainReasons());
		if (all.length > 0) return refuse(all);
		Sys.println(published);
		return 0;
	}

	/** Why the checkout is not the published main; a changelog commit that is not pushed yet is a release picked up, no reason. */
	private function mainReasons(): Array<String> {
		final branch: String = git(['branch', '--show-current']).check().out.trim();
		if (branch != BRANCH) return ['the checkout is on `$branch`: `git checkout $BRANCH`, then try again'];
		final reasons: Array<String> = [];
		final changed: Array<String> = git(['status', '--porcelain', '--untracked-files=no']).check().lines();
		if (changed.length > 0) reasons.push('the tree has uncommitted changes, first `${changed[0].trim()}`: commit or restore them');
		final behind: Int = git(['log', '--format=%h', '$BRANCH..$REMOTE/$BRANCH']).check().lines().length;
		if (behind > 0) reasons.push('$BRANCH lacks $behind commit(s) of $REMOTE: `git merge --ff-only $REMOTE/$BRANCH`');
		final ahead: Array<String> = landed('$REMOTE/$BRANCH..$BRANCH');
		if (ahead.length > 0) reasons.push('$REMOTE lacks ${ahead.length} commit(s) of $BRANCH, first `${ahead[0]}`: push them');
		return reasons;
	}

	/** Lands the section in `file` on main as the version's text, unless main has that text. */
	private function changelog(file: String, lock: MainCommitLock): Int {
		final section: String = File.getContent(file);
		final heading: Null<ReleaseHeading> = ReleaseNotes.headingOf(section);
		final wanted: String = '## $_version (${_world.today})';
		if (heading == null || heading.version != _version || heading.date != _world.today)
			return refuse(['the text is not one section headed `$wanted`, its own headings `###` or deeper']);
		final path: String = Path.join([_world.repo, ReleaseNotes.CHANGELOG]);
		final source: String = File.getContent(path);
		final placed: String = ReleaseNotes.placed(source, _version, section);
		if (ReleaseNotes.read(placed, _version) == null) return refuse(['the section has no paragraph, and haxelib shows its first one']);
		if (placed != source) return MainCommit.commit(_world.repo, {
			message: 'changelog: what $_version brings',
			paths: [ReleaseNotes.CHANGELOG],
			amend: false,
			trailers: []
		}, lock, () -> File.saveContent(path, placed));
		Sys.println('$BRANCH has this text of $_version');
		return 0;
	}

	/** Publishes main as it stands, fast-forward and past the scrub guard; prints its commit, the one the release is then of. */
	private function push(): Int {
		if ((_world.env(SCRUB_LIST) ?? '') == '') return refuse([
			'$SCRUB_LIST is not set, so nothing says which names must stay out of a push: set it and start Claude again'
		]);
		final head: String = commitOf(BRANCH);
		if (texts(head) == null) return refuse(['${ReleaseNotes.CHANGELOG} of $BRANCH has no text for $_version']);
		if (ScrubGuard.run(['--range', '$REMOTE/$BRANCH..$head'], _world.repo, _world.env) != 0) return refuse([
			'the scrub guard found the matches above, nothing is pushed: take them out of $BRANCH first'
		]);
		final pushed: Result = publish([REMOTE, '$head:refs/heads/$BRANCH']);
		if (!pushed.ok) return refuse(['the push of $BRANCH failed, ${pushed.firstError()}']);
		Sys.println(head);
		return 0;
	}

	/**
	 * What the user is asked before anything is public: the question on the first line, the commit the tag stands at now on the
	 * second (`NO_TAG` when nowhere), then both texts and what the answer starts. `since` is the commit the text was written from.
	 */
	private function ready(commit: String, since: Null<String>): Int {
		final said: Null<ReleaseTexts> = texts(commit);
		if (said == null) return refuse(['${ReleaseNotes.CHANGELOG} of $commit has no text for $_version']);
		final tagged: Null<String> = tagCommit();
		final subject: String = git(['log', '-1', '--format=%h "%s"', commit]).check().out.trim();
		final moved: String = tagged == null ? '' : ' The tag $_tag moves there from $tagged, where its run failed.';
		final trusted: Bool = ReleaseRegistries.npm(_world).byWorkflow;
		final first: String = trusted ? '' : ' npm needs one step of yours first, it is in the page.';
		final dated: String = said.date == _world.today ? '' : ' The text is dated ${said.date}, not today: `text` dates it anew.';
		Sys.println('Release anyparse $_version from $subject?$moved$dated$first');
		Sys.println(tagged ?? NO_TAG);
		Sys.println(
			'\nAfter `release`: the tag $_tag is pushed at $commit; its run tests the commit, publishes '
			+ '${ReleaseRegistries.NPM_PACKAGE} to npm and anyparse to haxelib, creates the GitHub release and installs both packages '
			+ 'on clean machines. A published version cannot be taken back.'
		);
		if (!trusted) Sys.println('\n$TRUSTED_PUBLISHER');
		final from: String = since ?? git(['log', '-1', '--format=%H', commit, '--', ReleaseNotes.CHANGELOG]).check().out.trim();
		final unsaid: Array<String> = landed('$from..$commit');
		if (unsaid.length > 0) Sys.println('\nLanded after the text was written:\n${unsaid.join('\n')}');
		Sys.println('\n--- the note on haxelib ---\n${said.note}\n\n--- the text of the GitHub release ---\n${said.body}');
		return 0;
	}

	/**
	 * Pushes the tag at `commit`, which starts the release. `replace` is where the user was shown the tag stood; any other place is
	 * refused, and so is a move once npm has the version.
	 */
	private function tag(commit: String, replace: String): Int {
		fetch();
		final tagged: Null<String> = tagCommit();
		if (tagged == commit) {
			Sys.println('$_tag is on $REMOTE at $commit');
			return 0;
		}
		if ((tagged ?? NO_TAG) != replace) return refuse([
			'$_tag stands at ${tagged ?? NO_TAG} and the user was shown $replace: nothing is pushed, ask again'
		]);
		if (ReleaseRegistries.npm(_world).used.contains(_version)) return refuse([
			'npm has $_version already, so its tag is neither made nor moved: pick a later version'
		]);
		final run: Null<ReleaseRun> = currentRun();
		if (run != null && ReleaseRuns.published(ReleaseRuns.jobs(_world, run))) return refuse([
			'the run of $_tag published $_version to npm, so its tag is not moved: `rerun` its failed jobs'
		]);
		if (!git(['merge-base', '--is-ancestor', commit, '$REMOTE/$BRANCH']).ok)
			return refuse(['$commit is not on $REMOTE/$BRANCH: push it first']);
		final lease: String = '--force-with-lease=$TAG_REF$_tag:${tagged ?? ''}';
		final pushed: Result = publish([lease, REMOTE, '$commit:$TAG_REF$_tag']);
		if (!pushed.ok) return refuse(['the push of $_tag failed, ${pushed.firstError()}']);
		Sys.println('$_tag is pushed at $commit');
		return 0;
	}

	/** Waits until the run of the pushed tag ends: 0 when it is green, 1 with the failed jobs and what to do, `NO_RUN` without one. */
	private function watch(): Int {
		final commit: Null<String> = tagCommit();
		if (commit == null) return refuse(['$_tag is not on $REMOTE: there is no run to watch']);
		var unanswered: Int = 0;
		var failure: Null<Exception> = null;
		while (unanswered < WATCH_PATIENCE) {
			failure = null;
			final run: Null<ReleaseRun> = try {
				ReleaseRuns.current(_world, _tag, commit);
			} catch (exception: Exception) {
				failure = exception;
				null;
			};
			unanswered = run == null ? unanswered + 1 : 0;
			if (run != null && run.finished) return ended(run);
			_world.pause(WATCH_EVERY_MS);
		}
		if (failure != null) throw failure;
		return refuse([
			'no run of ${ReleaseRuns.WORKFLOW} appeared for $_tag at $commit: see https://github.com/${ReleaseRuns.SLUG}/actions'
		], NO_RUN);
	}

	private function ended(run: ReleaseRun): Int {
		if (run.green) {
			Sys.println('the release run is green: ${run.url}');
			return 0;
		}
		final jobs: Array<ReleaseJob> = ReleaseRuns.jobs(_world, run);
		final npmHas: Bool = ReleaseRegistries.npm(_world).published.contains(_version);
		return refuse([
			'failed: ${ReleaseRuns.failed(jobs).join(', ')} (${run.url})',
			ReleaseRuns.advice(run, jobs, npmHas)
		]);
	}

	/** Runs the failed jobs of the ended run again, and waits until GitHub shows them started. */
	private function rerun(): Int {
		final before: Null<ReleaseRun> = currentRun();
		if (before == null) return refuse(['$_tag has no run to rerun']);
		if (!before.finished || before.green) {
			Sys.println('the run is not red: ${before.url}');
			return 0;
		}
		start(['run', 'rerun', before.id, '--failed']);
		return started('the rerun', after -> after.attempt > before.attempt || !after.finished);
	}

	/** Starts the run that releases to haxelib and GitHub a version npm has, and waits until GitHub shows it. */
	private function byHand(): Int {
		if (!ReleaseRegistries.npm(_world).published.contains(_version))
			return refuse(['npm does not show $_version, and a run by hand skips npm: `rerun` instead']);
		final before: Null<ReleaseRun> = currentRun();
		if (before != null && !before.finished) {
			Sys.println('a run is still going: ${before.url}');
			return 0;
		}
		start([
			'workflow',
			'run',
			ReleaseRuns.WORKFLOW,
			'-f',
			'version=$_version',
			'-f',
			'skip_npm=true'
		]);
		return started('the run by hand', after -> after.id != before?.id);
	}

	private function started(what: String, seen: ReleaseRun -> Bool): Int {
		for (_ in 0...START_ASKS) {
			_world.pause(START_EVERY_MS);
			final run: Null<ReleaseRun> = currentRun();
			if (run == null || !seen(run)) continue;
			Sys.println('$what has started: ${run.url}');
			return 0;
		}
		return refuse([
			'$what does not show on GitHub: see https://github.com/${ReleaseRuns.SLUG}/actions'
		]);
	}

	/** Whether the version is out, asked from outside: both registries, the GitHub release and its text, and the clean installs. */
	private function prove(): Int {
		final commit: Null<String> = tagCommit();
		if (commit == null) return refuse(['$_tag is not on $REMOTE']);
		final reasons: Array<String> = [];
		if (!ReleaseRegistries.npm(_world).published.contains(_version))
			reasons.push('npm does not show ${ReleaseRegistries.NPM_PACKAGE}@$_version');
		if (!ReleaseRegistries.haxelibHas(_world, _version)) reasons.push('haxelib does not show anyparse $_version');
		final page: Null<String> = ReleaseRuns.page(_world, _tag);
		if (page == null)
			reasons.push('GitHub has no release $_tag')
		else if (page != texts(commit)?.body)
			reasons.push('the text of the GitHub release $_tag is not the section of ${ReleaseNotes.CHANGELOG} at the tag');
		final run: Null<ReleaseRun> = currentRun();
		if (run == null || !ReleaseRuns.installs(ReleaseRuns.jobs(_world, run))) reasons.push('the clean installs are not all green');
		if (reasons.length > 0) return refuse(reasons);
		Sys.println('anyparse $_version is out: npm, haxelib, the GitHub release with its text, and the clean installs are green');
		return 0;
	}

	private function currentRun(): Null<ReleaseRun> {
		final commit: Null<String> = tagCommit();
		return commit == null ? null : ReleaseRuns.current(_world, _tag, commit);
	}

	/**
	 * Both texts of the version in the changelog of `commit`; null when it has none, as an older commit has no changelog at all.
	 */
	private function texts(commit: String): Null<ReleaseTexts> {
		return ReleaseNotes.read(git(['show', '$commit:${ReleaseNotes.CHANGELOG}']).out, _version);
	}

	private function lastVersion(tags: Array<String>): Null<String> {
		var last: Null<String> = null;
		for (tag in tags) {
			final version: Null<String> = versionOf(tag);
			if (version != null && (last == null || LandLock.newer(LandLock.versionOf(version), LandLock.versionOf(last)))) last = version;
		}
		return last;
	}

	/** The commit the tag stands at on origin; null when it is not there. */
	private function tagCommit(): Null<String> {
		return remoteTags()[_tag];
	}

	/** Each tag of origin with its commit; the row that names the commit of an annotated tag comes after the tag's own. */
	private function remoteTags(): Map<String, String> {
		return [ for (row in git(['ls-remote', '--tags', REMOTE]).check().lines()) {
			final cells: Array<String> = row.split('\t');
			cells[1].substr(TAG_REF.length).replace(PEELED, '') => cells[0];
		} ];
	}

	private function commitOf(ref: String): String {
		return git(['rev-parse', '--verify', '$ref^{commit}']).check().out.trim();
	}

	private function git(words: Array<String>): Result {
		return cmd('git -C ${_world.repo} $words').run();
	}

	private function fetch(): Void {
		git(['fetch', '--quiet', REMOTE]).check();
	}

	/** The commits of `span` that change more than the changelog, one line each. */
	private function landed(span: String): Array<String> {
		return git(['log', '--format=%h %s', span, '--', '.', ':(exclude)${ReleaseNotes.CHANGELOG}']).check().lines();
	}

	/** `git push`, one of the two moves that leave this machine: main, and the tag. */
	private function publish(words: Array<String>): Result {
		return git(['push', '--quiet'].concat(words));
	}

	/** Has GitHub start something in the repository. */
	private function start(words: Array<String>): Void {
		_world.gh(words.concat(['--repo', ReleaseRuns.SLUG]));
	}

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		return run(args, ReleaseNetwork.of(Repo.resolve(args.option('--repo'))));
	}

	/** One step of a release in `world`; answers the exit status. */
	public static function run(args: Args, world: ReleaseWorld): Int {
		final options: ReleaseOptions = {
			text: args.option('--text'),
			commit: args.option('--commit'),
			replace: args.option('--replace'),
			since: args.option('--since'),
			move: args.flag('--move'),
			lock: MainCommit.lockOf(args)
		};
		final words: Array<String> = args.positionals(['<step>', '<version>']);
		final subject: String = words[1];
		if (words[0] == 'line') return line(subject);
		if (versionOf('v$subject') == null) return refuse(['`$subject` is not a version of the form 1.2.3']);
		final release: Release = new Release(world, subject);
		return switch words[0] {
			case 'stand': release.stand();
			case 'preflight': release.preflight(options.move);
			case 'changelog': release.changelog(needed(options.text, '--text <file>'), options.lock);
			case 'push': release.push();
			case 'ready': release.ready(needed(options.commit, '--commit <sha>'), options.since);
			case 'tag': release.tag(needed(options.commit, '--commit <sha>'), options.replace ?? NO_TAG);
			case 'watch': release.watch();
			case 'rerun': release.rerun();
			case 'by-hand': release.byHand();
			case 'prove': release.prove();
			case step: throw new UsageError('unknown step `$step`');
		};
	}

	/** Prints the version the queue line `id` releases. */
	private static function line(id: String): Int {
		final named: Null<ReleaseLine> = try ReleaseLineParser.parse(id) catch (_: ParseError) null;
		if (named == null) return refuse([
			'the line `$id` names no version: the id of a release line is RELEASE-1-2-3, for the version 1.2.3'
		]);
		Sys.println('${named.major}.${named.minor}.${named.patch}');
		return 0;
	}

	private static function versionOf(tag: String): Null<String> {
		return try ReleaseTagParser.parse(tag).version catch (_: ParseError) null;
	}

	private static function needed(value: Null<String>, option: String): String {
		if (value == null || value == '') throw new UsageError('missing $option');
		return value;
	}

	/** Says each of `reasons` on its own line; answers `status`, the exit of a step that did not pass. */
	private static function refuse(reasons: Array<String>, status: Int = 1): Int {
		for (reason in reasons) Sys.stderr().writeString('release: $reason\n');
		return status;
	}

}
