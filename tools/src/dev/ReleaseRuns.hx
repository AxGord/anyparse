package dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import haxe.Exception;

using Lambda;
using StringTools;

/** One run of the release workflow. */
typedef ReleaseRun = {

	final id: String;

	/** Started by hand (`skip_npm`), not by the push of the tag. */
	final byHand: Bool;

	final attempt: Int;
	final finished: Bool;
	final green: Bool;

	/** How GitHub says it ended; empty while it runs. */
	final conclusion: String;

	/** The commit it runs on. */
	final commit: String;

	final url: String;

}

/** One job of a run and how it ended; `conclusion` is empty while it runs. */
typedef ReleaseJob = { final id: String; final name: String; final conclusion: String; }

/**
 * The one answer to "what became of the release run of a tag": the run that counts for it, its jobs, and which row of
 * docs/release.md § When a run fails a red one falls under. `ofBranch`, `jobs` and `red` read the runs of any workflow.
 */
@:nullSafety(Strict) final class ReleaseRuns {

	/** What GitHub calls a run or a job that was stopped before its end. */
	public static final CANCELLED: String = 'cancelled';

	/** The repository on GitHub. */
	public static final SLUG: String = 'AxGord/anyparse';

	/** The file of the release workflow. */
	public static final WORKFLOW: String = 'release.yml';

	/** How the name of every clean-install job starts. */
	private static final CLEAN_INSTALL: String = 'clean install by ';

	private static final NPM_JOB: String = 'npm';
	private static final SUCCESS: String = 'success';

	/** The jobs that did not run because an earlier one failed say nothing of their own. */
	private static final SILENT: Array<String> = [SUCCESS, 'skipped'];

	/**
	 * The run that speaks for `tag` standing at `commit`: the newest one started by hand since the tag was pushed there, else the
	 * one that push started; null when that push has no run (yet). A run of the same tag at another commit is of a moved tag.
	 */
	public static function current(world: ReleaseWorld, tag: String, commit: String): Null<ReleaseRun> {
		var byHand: Null<JValue> = null;
		for (run in listed(world, 'actions/workflows/$WORKFLOW/runs?per_page=50', 'workflow_runs')) {
			if (JValueTools.stringAt(run, 'event') != 'push')
				byHand ??= run
			else if (JValueTools.stringAt(run, 'head_branch') == tag && JValueTools.stringAt(run, 'head_sha') == commit)
				return read(byHand ?? run);
			else
				byHand = null;
		}
		return null;
	}

	/** The jobs of `run`, its latest attempt. */
	public static function jobs(world: ReleaseWorld, run: ReleaseRun): Array<ReleaseJob> {
		return listed(world, 'actions/runs/${run.id}/jobs?per_page=100', 'jobs')
			.map(job -> {
				id: JValueTools.text(JValueTools.field(job, 'id')) ?? '',
				name: JValueTools.stringAt(job, 'name') ?? '',
				conclusion: JValueTools.stringAt(job, 'conclusion') ?? ''
			});
	}

	/** The names of the `jobs` that ended neither green nor skipped. */
	public static function failed(jobs: Array<ReleaseJob>): Array<String> {
		return red(jobs).map(job -> job.name);
	}

	/** Whether every clean install ran and was green. */
	public static function installs(jobs: Array<ReleaseJob>): Bool {
		final routes: Array<ReleaseJob> = jobs.filter(job -> job.name.startsWith(CLEAN_INSTALL));
		return routes.length > 0 && routes.foreach(job -> job.conclusion == SUCCESS);
	}

	/** What docs/release.md § When a run fails says of the red `run`, `npmHas` being whether npm shows the version. */
	public static function advice(run: ReleaseRun, jobs: Array<ReleaseJob>, npmHas: Bool): String {
		return if (!npmHas && !published(jobs))
			failed(jobs).contains(NPM_JOB)
				? 'npm does not show the version: `rerun` the failed jobs'
				: 'nothing is published: `rerun` the failed jobs, or fix it on main and `move_tag`';
		else if (!run.byHand && !published(jobs))
			'npm shows the version though its job is not green: `by_hand`, a run that skips npm';
		else
			'npm has the version and a rerun does not publish it again: `rerun` the failed jobs, or `by_hand` for a run too old to rerun';
	}

	/** The text of the GitHub release of `tag`, its line ends as in the repository; null when there is no such release. */
	public static function page(world: ReleaseWorld, tag: String): Null<String> {
		final releases: JValue = JValueParser.parse(world.gh(['api', 'repos/$SLUG/releases?per_page=100']));
		for (release in JValueTools.items(releases)) if (JValueTools.stringAt(release, 'tag_name') == tag)
			return (JValueTools.stringAt(release, 'body') ?? '').replace('\r\n', '\n').rtrim();
		return null;
	}

	/** Whether the job that publishes to npm was green, which npm itself shows only some minutes later. */
	public static function published(jobs: Array<ReleaseJob>): Bool {
		return jobs.exists(job -> job.name == NPM_JOB && job.conclusion == SUCCESS);
	}

	/** The runs of `workflow` that the pushes of `branch` started, the newest first. */
	public static function ofBranch(world: ReleaseWorld, workflow: String, branch: String): Array<ReleaseRun> {
		return listed(world, 'actions/workflows/$workflow/runs?branch=$branch&event=push&per_page=50', 'workflow_runs').map(read);
	}

	/** The `jobs` that ended neither green nor skipped. */
	public static function red(jobs: Array<ReleaseJob>): Array<ReleaseJob> {
		return jobs.filter(job -> !SILENT.contains(job.conclusion));
	}

	private static function read(run: JValue): ReleaseRun {
		final id: String = JValueTools.text(JValueTools.field(run, 'id')) ?? throw new Exception('gh lists a run without an id');
		final conclusion: String = JValueTools.stringAt(run, 'conclusion') ?? '';
		return {
			id: id,
			byHand: JValueTools.stringAt(run, 'event') != 'push',
			attempt: Std.parseInt(JValueTools.text(JValueTools.field(run, 'run_attempt')) ?? '') ?? 1,
			finished: JValueTools.stringAt(run, 'status') == 'completed',
			green: conclusion == SUCCESS,
			conclusion: conclusion,
			commit: JValueTools.stringAt(run, 'head_sha') ?? '',
			url: JValueTools.stringAt(run, 'html_url') ?? ''
		};
	}

	private static function listed(world: ReleaseWorld, path: String, key: String): Array<JValue> {
		return JValueTools.items(JValueTools.field(JValueParser.parse(world.gh(['api', 'repos/$SLUG/$path'])), key));
	}

}
