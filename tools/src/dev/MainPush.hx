package dev;

import dev.MainCi.CiQueue;
import devkit.Args;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.io.Path;

using StringTools;

/** How a push of main ended; `commit` is main's. */
enum PushEnd {

	Pushed(commit: String);

	/**
	 * Origin had the commit: nothing was new, or another push carried it. `sent` when origin stands at the commit an earlier try sent
	 * in a push that failed: origin may have taken that push, and then no other process knows of it.
	 */
	Carried(commit: String, sent: Bool);

	/** Main must not go out as it is. */
	Refused(why: String);

	/** Origin was not reached, or the push ended as a failure; `sent` is the last commit a push of this run sent, if any. */
	Failed(why: String, sent: Null<String>);

}

/**
 * `dev main-push` — the one answer to "how does a landed main reach GitHub": a fast-forward of origin's main to the commit main
 * stands at, past the scrub guard, and never a force, a tag or another branch. It pushes main and not the slice, so whichever of
 * two close lands comes first carries both, and a push that failed is carried by the next. A release publishes main by its own
 * step (`Release`).
 */
@:nullSafety(Strict) final class MainPush {

	public static final USAGE: String = 'usage: dev main-push [--watch] [--repo <tree>] [--queue <file>] [--queue-cli <script>]';

	/** The branch that is pushed, here and on origin. */
	public static final BRANCH: String = 'main';

	/** Where main is published. */
	public static final REMOTE: String = 'origin';

	/** The ref a `fetch` leaves the published main in. */
	public static final PUBLISHED: String = 'refs/remotes/$REMOTE/$BRANCH';

	/** How many times origin is tried: a push that lost a race against another land's finds on the next try that it is carried. */
	private static inline final TRIES: Int = 3;

	private static inline final RETRY_MS: Int = 5000;

	/** The limit of one git call that reaches origin. */
	private static inline final CALL_LIMIT_MS: Int = 120000;

	public static function main(argv: Array<String>): Int {
		final args: Args = new Args(argv);
		return run(args, ReleaseNetwork.of(Repo.resolve(args.option('--repo'))));
	}

	/**
	 * Pushes the main of `world`, and with `--watch` waits for the CI of what it pushed, also when origin took a push whose call failed
	 * here; a commit another push carried is watched by that one. Answers 0 when origin has main and its CI, if watched, is not red.
	 */
	public static function run(args: Args, world: ReleaseWorld): Int {
		final watch: Bool = args.flag('--watch');
		final queue: CiQueue = {
			file: args.option('--queue') ?? Path.join([world.repo, LandSweep.QUEUE]),
			script: args.option('--queue-cli') ?? LessonsFile.queueCli()
		};
		args.done();
		return switch push(world) {
			case Pushed(commit):
				Sys.println('pushed $commit to $REMOTE/$BRANCH');
				watch ? MainCi.follow(world, commit, queue) : 0;
			case Carried(commit, sent):
				Sys.println('$REMOTE/$BRANCH has $commit already');
				watch && sent ? MainCi.follow(world, commit, queue) : 0;
			case Refused(why):
				Sys.println('refused, nothing is pushed: $why');
				1;
			case Failed(why, _):
				Sys.println('not pushed, the next main-push carries it: $why');
				1;
		}
	}

	/** Reads the published main into `PUBLISHED`; not ok when origin did not answer. */
	public static function fetch(world: ReleaseWorld): Result {
		return reach(world, ['fetch', '--quiet', '--no-tags', REMOTE, '+refs/heads/$BRANCH:$PUBLISHED']);
	}

	/** Whether the history of `commit` holds `other`. */
	public static function holds(world: ReleaseWorld, commit: String, other: String): Bool {
		return cmd('git -C ${world.repo} merge-base --is-ancestor $other $commit').run().ok;
	}

	public static function commitOf(world: ReleaseWorld, ref: String): String {
		return cmd('git -C ${world.repo} rev-parse --verify $ref^{commit}').text().trim();
	}

	/** Tries until origin has main or must not get it; only a failure is tried again. */
	private static function push(world: ReleaseWorld): PushEnd {
		var end: PushEnd = attempt(world, null);
		for (_ in 1...TRIES) switch end {
			case Failed(_, sent):
				world.pause(RETRY_MS);
				end = attempt(world, sent);
			case _:
		}
		return end;
	}

	/** One try; `sent` is the commit an earlier one sent in a push that failed. */
	private static function attempt(world: ReleaseWorld, sent: Null<String>): PushEnd {
		final fetched: Result = fetch(world);
		if (!fetched.ok) return Failed('$REMOTE did not answer, ${fetched.firstError()}', sent);
		final from: String = commitOf(world, PUBLISHED);
		final to: String = commitOf(world, 'refs/heads/$BRANCH');
		if (holds(world, from, to)) return Carried(to, from == sent);
		if (!holds(world, to, from))
			return Refused('$REMOTE/$BRANCH stands at $from, which $BRANCH ($to) does not hold, and only a fast-forward is pushed');
		final unclean: Null<String> = uncleanIn(world, from, to);
		if (unclean != null) return Refused(unclean);
		final pushed: Result = reach(world, ['push', '--quiet', '--no-follow-tags', REMOTE, '$to:refs/heads/$BRANCH']);
		return pushed.ok ? Pushed(to) : Failed('$REMOTE did not take it, ${pushed.firstError()}', to);
	}

	/** Runs git on origin; a server that never answers ends the call at its limit. */
	private static function reach(world: ReleaseWorld, words: Array<String>): Result {
		return cmd('git -C ${world.repo} $words').timeout(CALL_LIMIT_MS).run();
	}

	/**
	 * Why the commits of `from..to` must not be published, or null. The guard reads each by itself: a range is read as one diff, which
	 * does not show a name that one commit adds and a later one takes out, and the history that goes out holds both.
	 */
	private static function uncleanIn(world: ReleaseWorld, from: String, to: String): Null<String> {
		if ((world.env(ScrubGuard.LIST) ?? '') == '')
			return '${ScrubGuard.LIST} is not set, so nothing says which names must stay out of a push';
		for (commit in cmd('git -C ${world.repo} rev-list --reverse $from..$to').lines())
			if (ScrubGuard.run(['--range', '$commit^..$commit'], world.repo, world.env) != 0) return 'the scrub guard did not pass $commit';
		return null;
	}

}
