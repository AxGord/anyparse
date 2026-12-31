package unit.dev;

import anyparse.grammar.json.JValueParser;
import dev.CloudBrief;
import dev.CloudResult;
import dev.CloudRound;
import dev.LandCloud;
import dev.QueueFile;
import dev.ReconFacts;
import dev.Repo;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** `dev cloud-brief`: the committed template filled for a line of a scratch queue, and the lines it refuses. */
@:nullSafety(Strict) final class CloudBriefTest extends Test {

	private static final HEAD: String = 'tasks:\n  - id: C-1\n    status: running\n    priority: urgent\n';
	private static final BODY: String = '    text: |-\n      Keep `{{context}}` and "this".\n';
	private static final NOTES: String = '    notes:\n      - from: parent\n        date: 2026-12-28\n        text: the second form too\n';

	private static final LINE: String = '$HEAD    difficulty: 4\n    kind: bug\n    owner: Own\n    after: [ X-1 ]\n'
		+ '    touches: [ src/A.hx, "docs/a.md § b, c" ]\n$BODY$NOTES';

	/** The main checkout the lines of these tests are read in. */
	private static final MAIN: String = '/work/this';

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-LOSES-NOTES')
	public function testTheTaskHoldsTheLineWithItsNotes(): Void {
		final task: String = taskOf(brief(LINE));
		JValueParser.parse(task);
		for (part in [
			'"id": "C-1"',
			'"status": "pending"',
			'"difficulty": 4',
			'"kind": "bug"',
			'"owner": "Own"',
			'"docs/a.md § b, c"',
			'Keep `{{context}}` and \\"this\\".\\nNotes of the line:\\n- 2026-12-28 parent: the second form too"'
		]) Assert.stringContains(part, task);
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-RUNS-TO-THE-LAND')
	public function testTheTaskStopsBeforeTheLand(): Void {
		Assert.stringContains('"human_gate": "look"', taskOf(brief(LINE)));
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-WITHOUT-RUN')
	public function testTheBriefLeavesTheResultToItsCommand(): Void {
		final text: String = brief(LINE);
		Assert.stringContains('node bin/dev.js cloud-result C-1 --wt ', MarkdownFences.of(text, 'sh').join('\n'));
		Assert.stringContains('Line 1 of `${CloudResult.RUN}`', text);
		Assert.stringContains('The owner\'s look is the normal end of a READY run', text);
	}

	/** The version is written in one place, so the template may only point there. */
	@:pin('guard')
	public function testTheTemplatePointsAtTheNodePin(): Void {
		Assert.stringContains('`${LandCloud.NODE_PIN}` of `${LandCloud.SETUP}`', template());
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-TAKES-ANY-LINE')
	public function testALineTheBriefCannotCarryIsRefusedWithTheReason(): Void {
		refuses('$HEAD    difficulty: 4\n    workflow: engine-task\n$BODY', 'the workflow engine-task');
		refuses('$HEAD    difficulty: 4\n    repo: /elsewhere\n$BODY', 'the repository /elsewhere');
		refuses('$HEAD$BODY', 'no difficulty');
		refuses('$HEAD    difficulty: 4\n    sweep: apq fmt src --write\n$BODY', 'a sweep command');
		refuses(
			'$HEAD    difficulty: 4\n$BODY    notes:\n      - from: parent\n        date: 2026-12-28\n        text: |-\n          lost\n',
			'a text block'
		);
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-REFUSES-THE-PIPELINE')
	public function testALineOfThePipelineIsTaken(): Void {
		Assert.isNull(CloudBrief.refusal(line(LINE), MAIN));
		Assert.isNull(CloudBrief.refusal(line('$HEAD    difficulty: 4\n    workflow: slice-pipeline\n$BODY'), MAIN));
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-REFUSES-ITS-OWN-REPOSITORY')
	public function testALineThatNamesThisRepositoryIsTaken(): Void {
		Assert.isNull(CloudBrief.refusal(line('$HEAD    difficulty: 4\n    repo: $MAIN\n$BODY'), MAIN));
		Assert.isNull(CloudBrief.refusal(line('$HEAD    difficulty: 4\n    repo: $MAIN/\n$BODY'), MAIN));
	}

	/** The command compares with the main checkout, from a worktree too. */
	@:pin('control')
	@:killer('M-CLOUD-BRIEF-MAIN-CHECKOUT-UNKNOWN')
	public function testTheCommandTakesALineThatNamesTheMainCheckout(): Void {
		withQueue((queue, out) -> {
			final main: String = ReconFacts.mainOf(Repo.resolve(null));
			File.saveContent(queue, '$HEAD    difficulty: 4\n    repo: $main\n$BODY');
			final argv: Array<String> = ['C-1', '--queue', queue, '--out', out];
			Assert.equals('$out\n', CliFixture.captureStdout(() -> Assert.equals(0, CloudBrief.main(argv))));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-OPEN-MARK')
	public function testATemplateWithAMarkNothingFillsIsRefused(): Void {
		Assert.raises(() -> CloudBrief.compose('{{OTHER}} {{TASK}}', line(LINE)), Exception);
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-NO-TASK')
	public function testATemplateWithoutOnePlaceForTheTaskIsRefused(): Void {
		Assert.raises(() -> CloudBrief.compose('{{ID}}', line(LINE)), Exception);
		Assert.raises(() -> CloudBrief.compose('{{TASK}} {{TASK}}', line(LINE)), Exception);
	}

	/** What starts the session reads the brief from stdout, so nothing else may be printed there. */
	@:pin('control')
	@:killer('M-CLOUD-BRIEF-PRINTS-MORE')
	public function testTheCommandPrintsTheBriefAlone(): Void {
		withQueue((queue, _) -> {
			final printed: String = CliFixture.captureStdout(() -> Assert.equals(0, CloudBrief.main(['C-1', '--queue', queue])));
			Assert.equals(brief(LINE), printed);
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-OUT-IGNORED')
	public function testTheOutOptionWritesTheBriefAndPrintsItsPath(): Void {
		withQueue((queue, out) -> {
			final argv: Array<String> = ['C-1', '--queue', queue, '--out', out];
			final printed: String = CliFixture.captureStdout(() -> Assert.equals(0, CloudBrief.main(argv)));
			Assert.equals('$out\n', printed);
			Assert.isTrue(FileSystem.exists(out));
			if (FileSystem.exists(out)) Assert.equals(brief(LINE), File.getContent(out));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-PRIVATE-NAME')
	public function testALineWithAPrivateNameIsRefusedAndNothingIsWritten(): Void {
		withQueue((queue, out) -> {
			final names: String = '$out.names';
			File.saveContent(names, 'literal:the second form\n');
			final argv: Array<String> = ['C-1', '--queue', queue, '--out', out, '--private-names', names];
			Assert.equals('', CliFixture.captureStdout(() -> Assert.equals(1, CloudBrief.main(argv))));
			Assert.isFalse(FileSystem.exists(out));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-REFUSAL-EXIT')
	public function testAnUnknownLineAndARefusedOneExitOne(): Void {
		withQueue((queue, _) -> {
			Assert.equals(1, CloudBrief.main(['C-2', '--queue', queue]));
			File.saveContent(queue, HEAD + BODY);
			Assert.equals('', CliFixture.captureStdout(() -> Assert.equals(1, CloudBrief.main(['C-1', '--queue', queue]))));
		});
	}

	/** A session on an old engine must end before it pays for the build of the tools. */
	@:pin('guard')
	public function testTheTemplateReadsTheEngineStateBeforeItBuilds(): Void {
		final text: String = template();
		final state: Int = text.indexOf('`cat /opt/wf-market/engine-state`');
		Assert.isTrue(state >= 0 && state < text.indexOf('`haxe tools/dev.hxml`'));
	}

	/** The brief of a line this clone sent back names the pushed commit, and the session takes the input before the claim. */
	@:pin('control')
	@:killer('M-CLOUD-BRIEF-LOSES-THE-ROUND')
	public function testALineSentBackGetsTheBriefOfItsRound(): Void {
		withClone((repo, queue) -> {
			final commit: String = CloudResultFixture.git(repo, ['rev-parse', 'HEAD']);
			CloudResultFixture.tell(repo, ['update-ref', CloudRound.refOf('C-1'), commit]);
			var text: String = '';
			final told: String = CliFixture.captureStderr(() -> text = commanded(repo, queue));
			Assert.stringContains(CloudRound.refOf('C-1'), told);
			final taking: Int = text.indexOf('`node bin/dev.js cloud-round C-1 --take $commit`');
			Assert.isTrue(
				taking > text.indexOf('`node bin/dev.js cloud-take ') && taking < text.indexOf('\n2. '), 'after the queue, before the claim'
			);
			Assert.stringContains('`<wt>-logs/cloud/${CloudRound.FIXES}`', text);
			Assert.stringContains('`cloud/C-1-round`', text);
			Assert.equals(taskOf(brief(LINE)), taskOf(text));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-BRIEF-ALWAYS-A-ROUND')
	public function testALineNeverSentBackGetsTheBriefOfAnyRun(): Void {
		withClone((repo, queue) -> {
			CloudResultFixture.tell(repo, ['update-ref', CloudRound.refOf('C-2'), 'HEAD']);
			final text: String = commanded(repo, queue);
			Assert.equals(brief(LINE), text);
			Assert.isFalse(text.contains('FIX ROUND'));
			Assert.stringContains('```\n\n2. ', text);
		});
	}

	private static function refuses(queue: String, why: String): Void {
		Assert.stringContains(why, CloudBrief.refusal(line(queue), MAIN) ?? '');
	}

	private static function brief(queue: String): String {
		return CloudBrief.compose(template(), line(queue));
	}

	private static function template(): String {
		return File.getContent('${Repo.ofScript() ?? '.'}/${CloudBrief.TEMPLATE}');
	}

	private static function line(queue: String): QueueLine {
		return QueueFile.find(queue, 'C-1') ?? throw new Exception('no line C-1');
	}

	/** The task as the brief quotes it, the one fenced JSON document in it. */
	private static function taskOf(brief: String): String {
		final tasks: Array<String> = MarkdownFences.of(brief, 'json');
		Assert.equals(1, tasks.length);
		return tasks[0] ?? '';
	}

	private static function withQueue(body: (queue: String, out: String) -> Void): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('queue.yaml'), LINE);
			body(dir.file('queue.yaml'), dir.file('brief.md'));
		});
	}

	/** What the command prints for the line in the clone `repo`. */
	private static function commanded(repo: String, queue: String): String {
		return CliFixture.captureStdout(() -> Assert.equals(0, CloudBrief.main(['C-1', '--queue', queue, '--repo', repo])));
	}

	/** Gives `body` a clone with the committed templates and a queue with the line. */
	private static function withClone(body: (repo: String, queue: String) -> Void): Void {
		TempDir.with(scratch -> {
			final repo: String = LiveGitTree.make(scratch);
			FileSystem.createDirectory('$repo/${Path.directory(CloudBrief.TEMPLATE)}');
			for (file in [CloudBrief.TEMPLATE, CloudRound.TEMPLATE]) File.copy('${Repo.ofScript() ?? '.'}/$file', '$repo/$file');
			File.saveContent(scratch.file('queue.yaml'), LINE);
			body(repo, scratch.file('queue.yaml'));
		});
	}

}
