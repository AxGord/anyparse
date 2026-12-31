package unit.dev;

import dev.CloudResult;
import dev.CloudRound;
import dev.Dev;
import dev.GateReuse;
import dev.LandCloud;
import devkit.Command;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

/** How the command ended: its exit status and what it printed. */
private typedef RoundEnd = { final status: Int; final out: String; }

/** The clone that sends a round, its bare origin with the result of the line, and the input of the round. */
private typedef RoundCase = {

	/** The clone. */
	final repo: String;

	/** The directory with the input. */
	final input: String;

	/** The branches origin holds, by name. */
	final branches: () -> Array<String>;

	/** Runs the command for the line in the clone, with a private-names list that knows `hidden name`. */
	final run: (words: Array<String>) -> RoundEnd;

}

/** `dev cloud-round`: what goes to origin as a fix round, what stops it, and what the new session finds. */
@:nullSafety(Strict) final class CloudRoundTest extends Test {

	private static final ID: String = 'C-1';
	private static final RESULT: String = 'cloud/$ID-result';
	private static final ROUND: String = 'cloud/$ID-round';

	/** Where home directories stand on the cloud machine; a path below it is spelled in parts, since a push of this file is read too. */
	private static final HOMES: String = 'home';

	/** The files of a round; the record names a directory of the cloud machine, as a real one does. */
	private static final INPUT: Map<String, String> = [
		LandCloud.PATCH => 'a patch\r\nwith both line ends\n',
		GateReuse.FILE => '{"sweep":"/$HOMES/user/.wt/gate-sweep.json"}\n',
		CloudResult.REPORT => 'report\n',
		CloudResult.REVIEW => 'review\n',
		CloudRound.FIXES => 'the place C.f\n',
		CloudRound.COUNTS => 'review-rounds: 2\n'
	];

	@:pin('control')
	@:killer('M-CLOUD-ROUND-KEEPS-THE-RESULT')
	public function testTheRoundTakesThePlaceOfTheResult(): Void {
		withInput(round -> {
			send(round);
			Assert.same([ROUND, 'main'], round.branches());
			Assert.equals(head(round), CloudResultFixture.git(round.repo, ['rev-parse', CloudRound.refOf(ID)]));
			Assert.equals('', CloudResultFixture.git(round.repo, ['status', '--porcelain']));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-SENDS-ALL')
	public function testOnlyTheFilesOfARoundGoOut(): Void {
		withInput(round -> {
			File.saveContent('${round.input}/other.txt', 'left there by another step');
			send(round);
			final sent: String = CloudResultFixture.git(round.repo, ['ls-tree', '--name-only', head(round)]);
			Assert.same([
				GateReuse.FILE,
				CloudResult.REPORT,
				CloudResult.REVIEW,
				CloudRound.COUNTS,
				CloudRound.FIXES,
				LandCloud.PATCH
			], sent.split('\n'));
		});
	}

	/** The result's branch is gone after the first try, and a server may refuse the removal of a branch it does not have. */
	@:pin('control')
	@:killer('M-CLOUD-ROUND-NEEDS-THE-RESULT')
	public function testARoundIsSentWhenOriginHoldsNoResult(): Void {
		withInput(round -> {
			CloudResultFixture.tell(round.repo, ['push', '-q', 'origin', '--delete', RESULT]);
			judgedBy(round, 'while read old new ref; do case "$$old$$new" in *[!0]*) ;; *) exit 1;; esac; done');
			send(round);
			Assert.same([ROUND, 'main'], round.branches());
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-PUSH-FAILURE-HIDDEN')
	public function testARoundOriginDoesNotTakeIsToldAndChangesNothing(): Void {
		withInput(round -> {
			judgedBy(round, 'exit 1');
			refuses(round, 'the push failed: ');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-ORIGIN-SILENT')
	public function testAnOriginThatDoesNotAnswerIsToldSo(): Void {
		withInput(round -> {
			CloudResultFixture.tell(round.repo, ['remote', 'set-url', 'origin', '${round.input}/nowhere']);
			refuses(round, 'origin did not answer: ');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-ABSENT-ROUND-HIDDEN')
	public function testASessionWhoseRoundIsNotOnOriginIsToldSo(): Void {
		withInput(round -> {
			final end: RoundEnd = round.run(['--take', 'a1']);
			Assert.equals(1, end.status);
			Assert.stringContains('$ROUND was not fetched from origin: ', end.out);
			Assert.isFalse(FileSystem.exists(taken(round)));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-FIRST-STANDS')
	public function testALaterRoundTakesThePlaceOfTheEarlier(): Void {
		withInput(round -> {
			send(round);
			File.saveContent('${round.input}/${CloudRound.FIXES}', 'the place C.g\n');
			send(round);
			Assert.equals(0, round.run(['--take', head(round)]).status);
			Assert.equals('the place C.g\n', File.getContent('${taken(round)}/${CloudRound.FIXES}'));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-PRIVATE-NAME')
	public function testAPrivateNameInAnyFileStopsThePush(): Void {
		withInput(round -> for (name => text in INPUT) {
			File.saveContent('${round.input}/$name', '${text}a hidden name\n');
			refuses(round, '$name:');
			File.saveContent('${round.input}/$name', text);
		});
	}

	/** The record holds such a path of the cloud machine and goes out; the list was written here. */
	@:pin('control')
	@:killer('M-CLOUD-ROUND-HOME-PATH')
	public function testAHomePathInTheListStopsThePush(): Void {
		withInput(round -> {
			File.saveContent('${round.input}/${CloudRound.FIXES}', 'see /$HOMES/somebody/x\n');
			refuses(round, '${CloudRound.FIXES}:1: local path');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-UNCHECKED')
	public function testWithoutAListOfPrivateNamesNothingGoesOut(): Void {
		withInput(round -> refuses(round, 'no private-names list', ['--private-names', '${round.input}/absent']));
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-LOST-FILES')
	public function testAnInputWithoutOneOfItsFilesIsRefusedByName(): Void {
		withInput(round -> {
			FileSystem.deleteFile('${round.input}/${CloudRound.COUNTS}');
			refuses(round, 'holds no ${CloudRound.COUNTS}');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-EMPTY-LIST')
	public function testARoundWithNothingToDoIsRefused(): Void {
		withInput(round -> {
			File.saveContent('${round.input}/${CloudRound.FIXES}', '\n');
			refuses(round, '${CloudRound.FIXES} is empty');
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-UNPACKS-NOTHING')
	@:killer('M-CLOUD-ROUND-DROPS-LINE-ENDS')
	@:killer('M-CLOUD-ROUND-ADDS-LINE-ENDS')
	public function testTheSessionFindsTheInputByteForByte(): Void {
		withInput(round -> {
			send(round);
			final end: RoundEnd = round.run(['--take', head(round)]);
			Assert.same({ status: 0, out: '${taken(round)}\n' }, end);
			for (name => text in INPUT) Assert.equals(text, File.getContent('${taken(round)}/$name'));
			Assert.equals('', CloudResultFixture.git(round.repo, ['status', '--porcelain']));
		});
	}

	/** The brief names one commit, and the branch may hold a later round by the time the session reads it. */
	@:pin('control')
	@:killer('M-CLOUD-ROUND-TAKES-ANOTHER')
	public function testTheSessionTakesNoOtherRoundThanItsBriefNames(): Void {
		withInput(round -> {
			send(round);
			final first: String = head(round);
			File.saveContent('${round.input}/${CloudRound.FIXES}', 'the place C.g\n');
			send(round);
			final end: RoundEnd = round.run(['--take', first]);
			Assert.equals(1, end.status);
			Assert.stringContains('is another round than $first', end.out);
			Assert.isFalse(FileSystem.exists(taken(round)));
		});
	}

	@:pin('control')
	@:killer('M-CLOUD-ROUND-TWO-WAYS')
	public function testOneOfTheTwoStepsIsNamed(): Void {
		withInput(round -> {
			for (words in [[], ['--push', round.input, '--take', 'a1']]) {
				final said: String = CliFixture.captureStderr(() -> Assert.equals(2, round.run(words).status));
				Assert.stringContains('one of --push and --take', said);
			}
			Assert.same([RESULT, 'main'], round.branches());
		});
	}

	/** An attribute converts whatever `core.autocrlf` says. */
	@:pin('control')
	@:killer('M-CLOUD-ROUND-SENDS-BY-ATTRIBUTES')
	@:killer('M-CLOUD-ROUND-TAKES-BY-ATTRIBUTES')
	public function testAttributesOfTheUsersGitChangeNoLineEnd(): Void {
		withInput(round -> {
			final attributes: String = '${round.repo}/../attributes';
			File.saveContent(attributes, '* text eol=crlf\n');
			CloudResultFixture.tell(round.repo, ['config', 'core.attributesFile', attributes]);
			send(round);
			Assert.equals(0, round.run(['--take', head(round)]).status);
			for (name => text in INPUT) Assert.equals(text, File.getContent('${taken(round)}/$name'));
		});
	}

	/** Sends the input as it stands. */
	private static function send(round: RoundCase): Void {
		final end: RoundEnd = round.run(['--push', round.input]);
		Assert.same({ status: 0, out: 'pushed ${head(round)} to $ROUND\n' }, end);
	}

	/** The commit of the round that origin holds. */
	private static function head(round: RoundCase): String {
		return CloudResultFixture.git('${round.repo}/../origin.git', ['rev-parse', 'refs/heads/$ROUND']);
	}

	/** Asserts that the input is refused for `why` and that origin and the clone stay as they were. */
	private static function refuses(round: RoundCase, why: String, ?more: Array<String>): Void {
		final end: RoundEnd = round.run(['--push', round.input].concat(more ?? []));
		Assert.equals(1, end.status);
		Assert.stringContains(why, end.out);
		Assert.same([RESULT, 'main'], round.branches());
		Assert.equals('', CloudResultFixture.git(round.repo, ['for-each-ref', CloudRound.refOf(ID)]));
	}

	/** Gives origin a hook that judges each push by the shell text `body`. */
	private static function judgedBy(round: RoundCase, body: String): Void {
		final hook: String = '${round.repo}/../origin.git/hooks/pre-receive';
		File.saveContent(hook, '#!/bin/sh\n$body\n');
		Command.of(['chmod', '+x', hook]).check();
	}

	/** Where the claim of the line looks for its directory. */
	private static function taken(round: RoundCase): String {
		return '${FileSystem.fullPath('${round.repo}/..')}/.wt/anyparse/$ID-cloud';
	}

	private static function withInput(body: (round: RoundCase) -> Void): Void {
		TempDir.with(scratch -> {
			final repo: String = LiveGitTree.make(scratch);
			final origin: String = '$repo/../origin.git';
			final input: String = scratch.file('input');
			final list: String = scratch.file('names');
			Command.of(['git', 'init', '-q', '--bare', origin]).check();
			for (words in [
				['remote', 'add', 'origin', origin],
				['config', 'user.name', 't'],
				['config', 'user.email', 't@t'],
				['config', 'core.autocrlf', 'true'],
				['push', '-q', 'origin', 'HEAD:refs/heads/main', 'HEAD:refs/heads/$RESULT']
			]) CloudResultFixture.tell(repo, words);
			FileSystem.createDirectory(input);
			for (name => text in INPUT) File.saveContent('$input/$name', text);
			File.saveContent(list, 'literal:hidden name\n');
			body({
				repo: repo,
				input: input,
				branches: () -> CloudResultFixture.git(origin, ['for-each-ref', '--format=%(refname:lstrip=2)']).split('\n'),
				run: words -> {
					var status: Int = -1;
					final own: Array<String> = words.contains('--private-names') ? [] : ['--private-names', list];
					final argv: Array<String> = ['cloud-round', ID, '--repo', repo].concat(own).concat(words);
					final out: String = CliFixture.captureStdout(() -> status = Dev.run(argv));
					return { status: status, out: out };
				}
			});
		});
	}

}
