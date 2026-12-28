package dev;

import anyparse.grammar.json.JsonFormat;
import dev.QueueFile.QueueLine;
import dev.ReleaseRuns.ReleaseJob;
import dev.ReleaseRuns.ReleaseRun;
import devkit.Excerpt;
import haxe.Exception;
import sys.io.File;

using Lambda;
using StringTools;

/** The queue a red CI becomes a line of, and the queue CLI that writes it. */
typedef CiQueue = { final file: String; final script: String; }

/** What GitHub says of the CI of one commit of main, with the page of the run that says it. */
enum CiState {

	Running(url: String);
	Green(url: String);

	/** The run was stopped and a later push has one, `url`, which speaks for main from then on. */
	Replaced(url: String);

	/** `jobs` are those that count; none when the run broke before its first job. */
	Red(url: String, jobs: Array<ReleaseJob>);

	/** GitHub gave no answer, or shows no run of the commit. */
	Unread(why: String);

}

/**
 * The one answer to "what became of the CI of a pushed main, and who learns that it is red": `follow` waits for the run of the
 * commit and files a red one as an urgent queue line.
 */
@:nullSafety(Strict) final class MainCi {

	/** The file of the CI workflow. */
	public static final WORKFLOW: String = 'ci.yml';

	/** What the name of a job holds when its failure is only information and never makes main red. */
	public static final INFORMATIONAL: String = '(informational)';

	/** How the id of every line filed here starts; the commit ends it. */
	public static final LINE: String = 'MAIN-CI-RED';

	/** How often GitHub is asked. */
	private static inline final EVERY_MS: Int = 20000;

	/** How many asks the wait takes at most; the time limit of the pipeline's `main_push` state is longer. */
	private static inline final ASKS: Int = 180;

	/** How many asks in a row may go unanswered or find no run. */
	private static inline final PATIENCE: Int = 30;

	private static inline final DIFFICULTY: Int = 5;

	/** How many lines of the failed job's log the queue line carries. */
	private static inline final LOG_LINES: Int = 30;

	/** What GitHub writes before the error that ended a step; the lines after the last one are the job's cleanup. */
	private static final ERROR_MARK: String = '##[error]';

	/** Waits for the CI of `commit` and says how it ended; 0 unless it is red or could not be read. */
	public static function follow(world: ReleaseWorld, commit: String, queue: CiQueue): Int {
		return switch ended(world, commit) {
			case Green(url):
				Sys.println('the CI of $commit is green: $url');
				0;
			case Replaced(url):
				Sys.println('the CI of $commit was stopped, a newer push has its own: $url');
				0;
			case Red(url, jobs):
				Sys.println('the CI of $commit is red: $url');
				Sys.println(filed(world, commit, url, jobs, queue));
				1;
			case Running(url):
				Sys.println('the CI of $commit did not end in time: $url');
				1;
			case Unread(why):
				Sys.println('the CI of $commit is not known: $why');
				1;
		}
	}

	/** The last state of the CI of `commit`: how it ended, or where the wait gave up. */
	private static function ended(world: ReleaseWorld, commit: String): CiState {
		var state: CiState = stateOf(world, commit);
		var unread: Int = 0;
		for (_ in 1...ASKS) {
			switch state {
				case Running(_):
					unread = 0;
				case Unread(_) if (++unread < PATIENCE):
				case _:
					return state;
			}
			world.pause(EVERY_MS);
			state = stateOf(world, commit);
		}
		return state;
	}

	private static function stateOf(world: ReleaseWorld, commit: String): CiState {
		return try read(world, commit) catch (exception: Exception) Unread(exception.message);
	}

	/**
	 * A run past its time limit ends as a stopped one does. With no newer push it is red; with one, that push's run meets the same
	 * hang and answers for it.
	 */
	private static function read(world: ReleaseWorld, commit: String): CiState {
		final runs: Array<ReleaseRun> = ReleaseRuns.ofBranch(world, WORKFLOW, MainPush.BRANCH);
		final at: Int = runs.findIndex(run -> run.commit == commit);
		if (at < 0) return Unread('GitHub shows no run of $WORKFLOW for it');
		final run: ReleaseRun = runs[at];
		if (!run.finished) return Running(run.url);
		if (run.green) return Green(run.url);
		if (run.conclusion == ReleaseRuns.CANCELLED && at > 0) return Replaced(runs[at - 1].url);
		final red: Array<ReleaseJob> = ReleaseRuns.red(ReleaseRuns.jobs(world, run));
		final counted: Array<ReleaseJob> = red.filter(job -> !job.name.contains(INFORMATIONAL));
		return red.length > 0 && counted.length == 0 ? Green(run.url) : Red(run.url, counted);
	}

	/** Files the red run as one urgent line, unless a line of an earlier red run is still open; says what it did. */
	private static function filed(world: ReleaseWorld, commit: String, url: String, jobs: Array<ReleaseJob>, queue: CiQueue): String {
		final open: Null<QueueLine> = QueueFile.read(File.getContent(queue.file))
			.find(line -> line.id.startsWith(LINE) && LessonsFile.OPEN.contains(line.status));
		if (open != null) return 'no line is filed: ${open.id} is open for a red main already';
		final id: String = '$LINE-${GateTree.short(commit).toUpperCase()}';
		final row: LessonRowJson = {
			id: id,
			status: null,
			difficulty: DIFFICULTY,
			kind: 'bug',
			priority: 'urgent',
			touches: ['.github/workflows/$WORKFLOW'],
			text: 'The CI of main is red at $commit: $url\n${cause(world, jobs)}'
		};
		final refused: Null<String> = LessonsFile.addRow(
			queue.script, queue.file, LessonRowJsonWriter.write(row, JsonFormat.instance.compactWriteOptions)
		);
		return refused == null ? 'filed $id' : '$id is not filed: $refused';
	}

	/** The job that failed and the end of its log. The jobs GitHub stopped because of it say nothing, so they come last. */
	private static function cause(world: ReleaseWorld, jobs: Array<ReleaseJob>): String {
		final job: Null<ReleaseJob> = jobs.find(job -> job.conclusion != ReleaseRuns.CANCELLED) ?? jobs[0];
		if (job == null) return 'It has no failed job: GitHub could not start the workflow.';
		final others: Array<String> = [ for (other in jobs) if (other != job) '`${other.name}` (${other.conclusion})' ];
		final also: String = others.length == 0 ? '' : ' Not green either: ${others.join(', ')}.';
		return 'The job `${job.name}` ended as `${job.conclusion}`.$also The end of its log:\n${logEnd(world, job)}';
	}

	/** The last lines the log of `job` holds up to the error that ended it, without the job and step GitHub puts before each. */
	private static function logEnd(world: ReleaseWorld, job: ReleaseJob): String {
		final log: String = try {
			world.gh(['run', 'view', '--job', job.id, '--log-failed', '--repo', ReleaseRuns.SLUG]);
		} catch (exception: Exception) {
			return 'not read, ${exception.message}';
		}
		final lines: Array<String> = Excerpt.linesOf(log);
		var end: Int = lines.length;
		while (end > 0 && !lines[end - 1].contains(ERROR_MARK)) end--;
		return lines.slice(0, end == 0 ? lines.length : end)
			.slice(-LOG_LINES)
			.map(line -> line.split('\t').slice(2).join('\t').substr(0, Excerpt.MAX_WIDTH))
			.join('\n');
	}

}
