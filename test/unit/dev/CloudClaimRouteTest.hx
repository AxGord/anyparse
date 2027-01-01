package unit.dev;

import anyparse.util.Compare;
import dev.CloudRound;
import dev.Dev;
import dev.LandCloud;
import devkit.Command;
import devkit.Result;
import haxe.PosInfos;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.dev.WorkflowStates.WorkflowState;

/** A claimed queue line, and what this machine and origin hold of its cloud run. */
private typedef ClaimedLine = {

	/** The main checkout; its `origin` is a bare repository that holds no branch. */
	final project: String;

	/** The queue file of the project, whose one line this is. */
	final queue: String;

	/** Gives the session this value for `queue_file`, which holds the path of `queue` until then. */
	final queueFileIs: (value: String) -> Void;

	/** Where the line's worktree would stand. */
	final tree: String;

	/** The directory every later step asks for the result of the line. */
	final cloud: String;

	/** Gives the queue line the key the engine writes when the cloud run gave its result. */
	final resultCameBack: () -> Void;

	/** The states of `slice-pipeline` by name. */
	final states: Map<String, WorkflowState>;

	/** Runs the command of a state of `slice-pipeline` and answers the state it leads to. */
	final next: (state: String) -> Null<String>;

}

/**
 * Where a claimed line goes: the real command of the state `cloud_route` runs over a scratch project, and the `dev` call it makes is
 * answered by the real subcommand, in this process.
 */
@:nullSafety(Strict) final class CloudClaimRouteTest extends Test {

	private static final PIPELINE: String = '.claude/workflows/slice-pipeline.yaml';
	private static final LINE: String = 'CLOUD-CLAIM-TEST';
	private static final BRANCH: String = 'cloud/$LINE-result';

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-KEY-UNREAD', 'M-CLOUD-CLAIM-MAKES-NO-DIRECTORY')
	public function testALineWhoseResultCameBackGoesToItWithoutADirectory(): Void {
		withClaim(line -> {
			line.resultCameBack();
			Assert.equals('cloud_mark', line.next('cloud_route'));
			Assert.isTrue(FileSystem.exists(line.cloud), 'every later step asks the directory');
			Assert.equals('cloud_result', line.next('cloud_mark'));
			Assert.equals('cloud_mark', line.next('cloud_route'), 'a second claim goes the same way');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-EVERY-LINE')
	public function testAPlainLineIsWorkedHereAndOriginIsNotAsked(): Void {
		withClaim(line -> {
			loseOrigin(line);
			Assert.equals('prepare', line.next('cloud_route'));
			Assert.isFalse(FileSystem.exists(line.cloud));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-DIRECTORY-IS-ENOUGH', 'M-CLOUD-CLAIM-DIRECTORY-STAYS')
	public function testADirectoryOfARunThatGaveNoResultIsNoClaim(): Void {
		withClaim(line -> for (left in [[], ['run.md']]) {
			FileSystem.createDirectory(line.cloud);
			for (name in left) File.saveContent('${line.cloud}/$name', 'RESULT: STOPPED\n');
			Assert.equals('prepare', line.next('cloud_route'));
			Assert.isFalse(FileSystem.exists(line.cloud), 'no later step takes the line for a cloud one');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-BRANCH-UNREAD')
	public function testADirectoryMadeByHandStillFindsTheBranchOfOrigin(): Void {
		withClaim(line -> {
			FileSystem.createDirectory(line.cloud);
			Command.of(['git', 'push', '-q', 'origin', 'HEAD:refs/heads/$BRANCH']).at(line.project).check();
			Assert.equals('cloud_mark', line.next('cloud_route'));
			Assert.equals('cloud_result', line.next('cloud_mark'));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-ORIGIN-SILENT')
	public function testAnOriginThatDoesNotAnswerSaysNothingOfTheResult(): Void {
		withClaim(line -> {
			FileSystem.createDirectory(line.cloud);
			loseOrigin(line);
			Assert.equals('prepare_failed', line.next('cloud_route'));
			Assert.isTrue(FileSystem.exists(line.cloud));
		});
	}

	/** The queue of a cloud session never holds the key: there the files `dev cloud-round --take` put down are the claim. */
	@:pin('control')
	@:killer('M-CLOUD-CLAIM-ROUND-UNSEEN')
	public function testAFixRoundInTheCloudGoesOnFromItsFiles(): Void {
		withClaim(line -> {
			loseOrigin(line);
			FileSystem.createDirectory(line.cloud);
			for (name in [LandCloud.PATCH, CloudRound.FIXES]) File.saveContent('${line.cloud}/$name', 'text\n');
			Assert.equals('cloud_mark', line.next('cloud_route'));
			Assert.equals('fix_tree', line.next('cloud_mark'));
		});
	}

	/** The line keeps its key for good, so what was made of the result here is what says that the result is used up. */
	@:pin('control')
	@:killer('M-CLOUD-CLAIM-LANDED-AGAIN')
	public function testAResultAFixRoundHereGoesOnFromIsNotLandedAgain(): Void {
		withClaim(line -> {
			line.resultCameBack();
			FileSystem.createDirectory('${line.tree}-logs/cloud');
			Assert.equals('prepare', line.next('cloud_route'));
			Assert.isFalse(FileSystem.exists(line.cloud));
		});
	}

	/** The parent's choice at the question about a result that cannot be landed holds for every later claim. */
	@:pin('guard')
	public function testAResultTheParentPutsAsideIsWorkedHereFromThenOn(): Void {
		withClaim(line -> {
			line.resultCameBack();
			Assert.equals('cloud_mark', line.next('cloud_route'));
			Assert.equals('cloud_here', line.states['cloud_ask']?.transitions['here']);
			Assert.equals('prepare', line.next('cloud_here'));
			Assert.equals('prepare', line.next('cloud_route'));
			Assert.isFalse(FileSystem.exists(line.cloud));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-UNKNOWN-LINE')
	public function testALineTheQueueDoesNotHoldIsNotWorkedFromNothing(): Void {
		withClaim(line -> {
			File.saveContent(line.queue, 'tasks:\n');
			Assert.equals('prepare_failed', line.next('cloud_route'));
		});
	}

	/** A dispatcher gives its sessions `queue_file`; one that starts `slice-pipeline` by itself has an empty value in each command. */
	@:pin('control')
	@:killer('M-CLOUD-CLAIM-EMPTY-QUEUE-IS-A-PATH')
	public function testASessionNoDispatcherStartedReadsTheQueueOfItsProject(): Void {
		withClaim(line -> {
			line.queueFileIs('');
			Assert.equals('prepare', line.next('cloud_route'));
			Assert.equals('sweep_probe', line.next('prepare'));
			line.resultCameBack();
			Assert.equals('cloud_mark', line.next('cloud_route'));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-CLAIM-NAMED-QUEUE-UNREAD')
	public function testAQueueFileThatIsNotThereIsNotReplacedByAnother(): Void {
		withClaim(line -> {
			line.queueFileIs('${line.queue}.gone');
			Assert.equals('prepare_failed', line.next('cloud_route'));
		});
	}

	/** Each of these holds with an empty value, or is out of reach of it. What reads the key anywhere else fails in such a session. */
	@:pin('guard')
	public function testOnlyTheClaimReadsTheQueueFileOfTheDispatcher(): Void {
		WorkflowStates.with(PIPELINE, states -> {
			final readers: Array<String> = [ for (name => state in states) if (WorkflowStates.reads(state, 'queue_file')) name ];
			readers.sort(Compare.compareString);
			Assert.same(['cloud_route', 'misrouted', 'prepare'], readers);
		});
	}

	private static function loseOrigin(line: ClaimedLine): Void {
		Command.of(['git', 'remote', 'set-url', 'origin', '${line.project}-nowhere']).at(line.project).check();
	}

	/** Gives `body` a claimed line that was never sent to the cloud. */
	private static function withClaim(body: (line: ClaimedLine) -> Void, ?pos: PosInfos): Void {
		WorkflowStates.with(
			PIPELINE, states -> TempDir.with(scratch -> {
				final project: String = LiveGitTree.make(scratch);
				final origin: String = scratch.file('origin.git');
				final tree: String = scratch.file('wt/$LINE');
				final queue: String = '$project/.claude/batch/queue.yaml';
				var queueFile: String = queue;
				final asked: String = scratch.file('asked');
				final node: String = scratch.file('shims/node');
				Command.of(['git', 'init', '-q', '--bare', origin]).check();
				Command.of(['git', 'remote', 'add', 'origin', origin]).at(project).check();
				for (file in [tree, node, queue]) FileSystem.createDirectory(Path.directory(file));
				File.saveContent(queue, queueOf([]));
				function run(state: WorkflowState, answer: Int): Int {
					File.saveContent(asked, '');
					File.saveContent(node, '#!/bin/sh\necho "$$@" > $asked\nexit $answer\n');
					Command.of(['chmod', '+x', node]).check();
					final ran: Result = WorkflowStates.shell(state)
						.at(project)
						.env('PATH', '${Path.directory(node)}:${Sys.getEnv('PATH') ?? ''}')
						.env('WF_PROJECT_ROOT', project)
						.env('WT_ROOT', Path.directory(tree))
						.env('SLICE', LINE)
						.env('QUEUE', queueFile)
						.env('WT', tree)
						.run();
					return ran.status ?? -1;
				}
				body({
					project: project,
					queue: queue,
					queueFileIs: value -> queueFile = value,
					tree: tree,
					cloud: '$tree-cloud',
					resultCameBack: () -> File.saveContent(queue, queueOf(['    cloud_result: $BRANCH'])),
					states: states,
					next: name -> {
						final state: Null<WorkflowState> = states[name];
						if (state == null) return null;
						final first: Int = run(state, 0);
						final words: Array<String> = File.getContent(asked).split('\n')[0].split(' ');
						if (words[0] != 'bin/dev.js') return WorkflowStates.nextOf(state, first);
						// the state runs in the main checkout, this process does not
						final answer: Int = Dev.run(words.slice(1).concat(['--repo', project]));
						return WorkflowStates.nextOf(state, run(state, answer));
					}
				});
			}),
			pos
		);
	}

	/** A queue whose one line has these fields beside its own. */
	private static function queueOf(fields: Array<String>): String {
		return ['tasks:', '  - id: $LINE', '    status: running'].concat(fields).concat(['    text: |-', '      a line', '']).join('\n');
	}

}
