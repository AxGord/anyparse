package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.CloudBrief;
import dev.CloudTake;
import dev.CloudTaskJson;
import dev.QueueFile;
import dev.Repo;
import dev.TokenTranscript;
import devkit.Args.UsageError;
import devkit.Command;
import haxe.Exception;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/** `dev cloud-take`: the task of a brief taken by its digest, over a scratch transcript and a stand-in for the queue CLI. */
@:nullSafety(Strict) final class CloudTakeTest extends Test {

	private static final LINE: String = 'tasks:\n  - id: C-1\n    status: running\n    difficulty: 4\n    owner: Own\n'
		+ '    touches: [ src/A.hx ]\n    text: |-\n      Two "words"\n      and `code`.\n';

	/** What the session runs is in the brief itself: the command with the digest of the task beside it. */
	@:pin('control')
	@:killer('M-CLOUD-TAKE-NOTHING')
	public function testTheBriefNamesTheCommandThatTakesItsTask(): Void {
		final task: CloudTaskJson = task();
		final digest: String = CloudBrief.digest(task);
		Assert.stringContains('node bin/dev.js cloud-take $digest ', brief());
		Assert.equals(CloudBrief.row(task), taken(['another prompt', brief()], digest));
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-ANY-TASK')
	public function testATaskThatChangedOnItsWayIsNotTaken(): Void {
		final digest: String = CloudBrief.digest(task());
		for (lost in ['  "human_gate": "look",\n', '  "owner": "Own",\n', 'and `code`']) {
			final changed: String = brief().split(lost).join('');
			Assert.notEquals(brief(), changed);
			Assert.equals('', taken([changed], digest), 'taken without $lost');
		}
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-EMPTY-ROW', 'M-CLOUD-TAKE-GATE-UNTOLD')
	public function testTheQueueCliIsHandedTheWholeLineAndTheHeader(): Void {
		withCli(0, (script, file, log) -> {
			final argv: Array<String> = [CloudBrief.digest(task()), '--brief', file, '--queue-cli', script];
			final printed: String = CliFixture.captureStdout(() -> Assert.equals(0, CloudTake.main(argv)));
			Assert.equals('C-1 added, human_gate look\n', printed);
			final row: String = CloudBrief.row(task());
			Assert.equals('--add\n$row\n--header-set\noverlap=files\n--header-set\nrecord_merge=anyparse\n', File.getContent(log));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-REFUSAL-LOST')
	public function testALineTheQueueCliRefusesExitsOne(): Void {
		withCli(2, (script, file, _) -> {
			final argv: Array<String> = [CloudBrief.digest(task()), '--brief', file, '--queue-cli', script];
			Assert.equals('', CliFixture.captureStdout(() -> Assert.equals(1, CloudTake.main(argv))));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-ANY-TASK')
	public function testAnotherDigestExitsOneAndRunsNothing(): Void {
		withCli(0, (script, file, log) -> {
			Assert.equals(1, CloudTake.main(['0000', '--brief', file, '--queue-cli', script]));
			Assert.isFalse(FileSystem.exists(log));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-FIRST-PROJECT')
	public function testTheTranscriptOfTheSessionHoldsTheBriefAsItWasSent(): Void {
		TempDir.with(dir -> {
			for (project in ['a', 'b']) FileSystem.createDirectory(dir.file('.claude/projects/$project'));
			final file: String = dir.file('.claude/projects/b/s-1.jsonl');
			final sent: String = JsonFormat.instance.quote(brief());
			File.saveContent(file, '{"type":"user","message":{"role":"user","content":$sent}}\n');
			final home: Map<String, String> = ['HOME' => dir.path, 'CLAUDE_CODE_SESSION_ID' => 's-1'];
			final found: String = CloudTake.transcript(name -> home[name]);
			Assert.equals(file, found);
			final texts: Array<String> = found == file ? TokenTranscript.userTexts(found) : [];
			Assert.equals(CloudBrief.row(task()), taken(texts, CloudBrief.digest(task())));
			final config: Map<String, String> = ['CLAUDE_CONFIG_DIR' => dir.file('.claude'), 'CLAUDE_CODE_SESSION_ID' => 's-1'];
			Assert.equals(file, CloudTake.transcript(name -> config[name]));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-TAKE-NO-TRANSCRIPT')
	public function testASessionWithoutATranscriptIsToldSo(): Void {
		TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('.claude/projects/a'));
			final home: Map<String, String> = ['HOME' => dir.path];
			Assert.raises(() -> CloudTake.transcript(name -> home[name]), UsageError);
			home['CLAUDE_CODE_SESSION_ID'] = 's-1';
			Assert.raises(() -> CloudTake.transcript(name -> home[name]), Exception);
		});
	}

	/** The task `CloudTake` finds, as the queue CLI would get it, or an empty text. */
	private static function taken(texts: Array<String>, digest: String): String {
		final found: Null<CloudTaskJson> = CloudTake.find(texts, digest);
		return found == null ? '' : CloudBrief.row(found);
	}

	private static function task(): CloudTaskJson {
		return CloudBrief.task(line());
	}

	private static function brief(): String {
		return CloudBrief.compose(File.getContent('${Repo.ofScript() ?? '.'}/${CloudBrief.TEMPLATE}'), line());
	}

	private static function line(): QueueLine {
		return QueueFile.find(LINE, 'C-1') ?? throw new Exception('no line C-1');
	}

	/** A copy of the brief and a queue CLI that logs its arguments, one a line, and exits `status`. */
	private static function withCli(status: Int, body: (script: String, file: String, log: String) -> Void): Void {
		TempDir.with(dir -> {
			final script: String = dir.file('wf-queue');
			final log: String = dir.file('log');
			File.saveContent(script, '#!/bin/sh\nprintf "%s\\n" "$$@" >> "$log"\necho told >&2\nexit $status\n');
			Command.of(['chmod', '+x', script]).check();
			File.saveContent(dir.file('brief.md'), brief());
			body(script, dir.file('brief.md'), log);
		});
	}

}
