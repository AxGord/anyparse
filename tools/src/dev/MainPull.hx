package dev;

import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Lease;
import devkit.Result;

using StringTools;

/** How a pull of main ended; no end of it moves main anywhere but forward to the published one. */
enum PullEnd {

	/** Main stands at `commit`, which holds the published one. */
	Held(commit: String);

	Moved(from: String, to: String);

	/** Main stays at `commit`, though the published one may be newer. */
	Stayed(commit: String, why: String);

}

/**
 * `dev main-pull` — the one answer to "how does a cloud checkout's local main get origin's main": a fast-forward of the checked-out
 * main, never a reset and never a push. A checkout is a cloud one when it declares nothing private (`PrivateDeclaration`); on any
 * other machine main moves by its own lands, so nothing is asked and nothing is said.
 *
 * It exits 0 however the pull ends: a run that does not get the published main goes on with the one it has, and the line says so.
 */
@:nullSafety(Strict) final class MainPull {

	public static final USAGE: String = 'usage: dev main-pull [--tools <log>] [--repo <tree>]';

	/**
	 * The builds a slice's steps take from the main checkout: the merge driver of a rebase and the developer CLI. One call builds both,
	 * since a `BuildStamp` holds only while no other binary of the tree changed.
	 */
	private static final TOOLS: Array<Array<String>> = [['bin/apq-js.hxml'], ['tools/dev.hxml']];

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		return run(args, ReleaseNetwork.of(Repo.resolve(args.option('--repo'))));
	}

	/** Moves the main of `world`, or with `--tools` builds its tools instead when they are not of the main it stands at. */
	public static function run(args: Args, world: ReleaseWorld): Int {
		final log: Null<String> = args.option('--tools');
		args.done();
		if (!PrivateDeclaration.declared()) return 0;
		final said: Null<String> = log == null ? told(pull(world)) : build(world.repo, log);
		if (said != null) Sys.println(said);
		return 0;
	}

	private static function pull(world: ReleaseWorld): PullEnd {
		final branch: String = 'refs/heads/${MainPush.BRANCH}';
		final from: String = MainPush.commitOf(world, branch);
		final checkedOut: String = cmd('git -C ${world.repo} rev-parse --symbolic-full-name HEAD').text().trim();
		if (checkedOut != branch) return Stayed(from, '${world.repo} has $checkedOut checked out');
		final fetched: Result = MainPush.fetch(world);
		if (!fetched.ok) return Stayed(from, '${MainPush.REMOTE} did not answer, ${fetched.firstError()}');
		final to: String = MainPush.commitOf(world, MainPush.PUBLISHED);
		if (MainPush.holds(world, from, to)) return Held(from);
		if (!MainPush.holds(world, to, from))
			return Stayed(from, 'it holds commits that ${MainPush.REMOTE}\'s, at $to, does not, and only a fast-forward is taken');
		final merged: Result = cmd('git -C ${world.repo} merge --quiet --ff-only $to').run();
		return merged.ok ? Moved(from, to) : Stayed(from, 'the fast-forward to $to failed, ${merged.firstError()}');
	}

	private static function told(end: PullEnd): String {
		final main: String = 'local ${MainPush.BRANCH}';
		return switch end {
			case Held(commit): '$main: at $commit, ${MainPush.REMOTE} has nothing newer';
			case Moved(from, to): '$main: moved from $from to $to, ${MainPush.REMOTE}\'s';
			case Stayed(commit, why): '$main: stays at $commit, the run goes on with it: $why';
		};
	}

	/** Builds the tools of `repo` unless they are the build of its content already; what went wrong, or null. */
	private static function build(repo: String, log: String): Null<String> {
		return switch Binaries.compileBuilds(repo, log, TOOLS, Lease.ofEnvironment()) {
			case Failed(why), NotRun(why): 'the tools of local ${MainPush.BRANCH} stay as they were, their build failed ($log): $why';
			case Passed, Skipped(_): null;
		};
	}

}
