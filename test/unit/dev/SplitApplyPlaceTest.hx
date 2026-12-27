package unit.dev;

import dev.SplitApply;
import dev.SplitLinesJsonParser;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** `dev split-apply`: what the split line owes its parent and its place in the file go to its parts, over a scratch queue and queue CLI. */
@:nullSafety(Strict) final class SplitApplyPlaceTest extends Test {

	private static inline final DUTY: String = 'tell: the page is out';
	private static inline final CLEARED: String = '--edit|PAR-1|--set|on_end_tell_parent=';

	@:pin('control')
	@:killer('M-SPLIT-PLACE')
	public function testThePartsStandWhereTheSplitLineStood(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, apply(dir, [part('NEW-1'), part('NEW-2')]));
			final made: Array<String> = calls(dir);
			Assert.equals('--add-batch|${dir.file('applied.json')}|--after|PAR-1|--split|PAR-1', made[made.length - 1]);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-CARRIER')
	public function testTheDutyGoesToTheLastPartNoOtherWaitsFor(): Void {
		TempDir.with(dir -> {
			final list: Array<String> = [part('NEW-1'), part('NEW-2', ', "after": ["NEW-1", "NEW-3"]'), part('NEW-3')];
			Assert.equals(0, apply(dir, list));
			Assert.same(['NEW-2'], owing(dir));
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-CLEARED')
	public function testTheDutyLeavesTheSplitLineBeforeTheMarkEndsIt(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, apply(dir, [part('NEW-1')]));
			final made: Array<String> = calls(dir);
			Assert.equals(2, made.length);
			Assert.equals(CLEARED, made[0]);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-OWN')
	public function testAPartThatNamesADutyKeepsItsOwnAndNoOtherGetsOne(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, apply(dir, [part('NEW-1', ', "on_end_tell_parent": "its own"'), part('NEW-2')]));
			Assert.same(['NEW-1'], owing(dir, 'its own'));
			Assert.same([], owing(dir));
			Assert.equals(CLEARED, calls(dir)[0]);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-UNCLEARED')
	public function testADutyTheQueueCliKeepsRefusesTheSplit(): Void {
		TempDir.with(dir -> {
			Assert.equals(SplitApply.EXIT_REFUSED, apply(dir, [part('NEW-1')], '--edit*'));
			Assert.same([CLEARED], calls(dir));
			Assert.isFalse(FileSystem.exists(dir.file('applied.json')));
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-WAITS')
	public function testAPartThatWaitsForALowerPriorityIsReportedOnTheSplitLine(): Void {
		TempDir.with(dir -> {
			final list: Array<String> = [
				part('NEW-1', ', "after": ["LATER-1", "HUMAN-1", "ENDED-1"]'),
				part('NEW-2', ', "priority": "normal", "after": ["LATER-1", "NEW-1"]'),
				part('NEW-3', ', "after": ["NEW-1", "NEW-2"]')
			];
			tree(dir);
			final verdict: SplitVerdict = SplitApply.check('PAR-1', '[${list.join(', ')}]', queue(), dir.path);
			Assert.equals(
				'SPLIT PAR-1 -> NEW-1, NEW-2, NEW-3; NEW-1 (urgent) waits for LATER-1 (normal); NEW-1 (urgent) waits for HUMAN-1 (low); '
				+ 'NEW-3 (urgent) waits for NEW-2 (normal)',
				SplitApply.summary('PAR-1', verdict.lines, verdict.waits)
			);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-RESTORED')
	public function testABatchTheQueueCliRefusesGivesTheDutyBack(): Void {
		TempDir.with(dir -> {
			Assert.equals(SplitApply.EXIT_REFUSED, apply(dir, [part('NEW-1')], '--add-batch*'));
			final made: Array<String> = calls(dir);
			Assert.equals('$CLEARED$DUTY', made[made.length - 1]);
			Assert.isFalse(FileSystem.exists(dir.file('applied.json')));
		});
	}

	public function testADutyTheQueueCliDoesNotTakeBackIsPrintedWithTheRefusal(): Void {
		TempDir.with(dir -> {
			final printed: String = printed(dir, [part('NEW-1')], '--add-batch*|*parent=tell*');
			Assert.equals(
				'split of PAR-1 refused by the queue CLI: no; PAR-1 also lost its on_end_tell_parent, set it again: $DUTY', printed
			);
		});
	}

	public function testTheRunPrintsTheSplitLineAlone(): Void {
		TempDir.with(dir -> Assert.equals('SPLIT PAR-1 -> NEW-1', printed(dir, [part('NEW-1')])));
	}

	public function testALineWithoutADutyGivesNoneAndTheQueueCliGetsOneCall(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, apply(dir, [part('NEW-1')], 'none', false));
			Assert.equals(1, calls(dir).length);
			Assert.same([], owing(dir, ''));
			Assert.equals(SplitApply.EXIT_REFUSED, apply(dir, [part('NEW-1')], '--add-batch*', false));
			Assert.equals(1, calls(dir).length);
		});
	}

	public function testPartsThatWaitForEachOtherAreLeftForTheQueueCliToRefuse(): Void {
		TempDir.with(dir -> {
			Assert.equals(0, apply(dir, [part('NEW-1', ', "after": ["NEW-2"]'), part('NEW-2', ', "after": ["NEW-1"]')]));
			Assert.same(['NEW-2'], owing(dir));
		});
	}

	public function testAPartOfNoPriorityCountsAsNormalAndStaysWithoutOne(): Void {
		TempDir.with(dir -> {
			tree(dir);
			final list: String = '[${part('NEW-1', ', "after": ["LATER-1", "HUMAN-1"]')}]';
			final verdict: SplitVerdict = SplitApply.check('PAR-1', list, queue(false), dir.path);
			Assert.isNull(verdict.lines[0].priority);
			Assert.same(['NEW-1 (normal) waits for HUMAN-1 (low)'], verdict.waits);
		});
	}

	@:pin('control')
	@:killer('M-SPLIT-DUTY-BLANK')
	public function testABlankDutyOfAPartIsNoneAndTheSplitLinesOneMoves(): Void {
		TempDir.with(dir -> for (blank in ['', '  ']) {
			final named: String = ', "on_end_tell_parent": "$blank"';
			Assert.equals(0, apply(dir, [part('NEW-1', named), part('NEW-2', named)]));
			Assert.same(['NEW-2'], owing(dir));
			Assert.same([], owing(dir, blank));
		});
	}

	/**
	 * Runs the command on `list`; the queue CLI records its arguments, one call a line, and fails a call that matches the shell
	 * pattern `refuse`. A line that is not `owed` has neither a duty nor a priority.
	 */
	private static function apply(dir: TempDir, list: Array<String>, refuse: String = 'none', owed: Bool = true): Int {
		final script: String = dir.file('queue-cli.sh');
		final log: String = dir.file('calls.txt');
		File.saveContent(log, '');
		File.saveContent(
			script, '#!/bin/sh\nshift\n(IFS="|"; printf \'%s\\n\' "$$*") >> "$log"\ncase "$$*" in $refuse) echo no >&2; exit 1;; esac\n'
		);
		js.node.Fs.chmodSync(script, 493);
		File.saveContent(dir.file('lines.json'), '[${list.join(', ')}]');
		File.saveContent(dir.file('queue.yaml'), queue(owed));
		tree(dir);
		return SplitApply.main([
			'PAR-1',
			'--lines',
			dir.file('lines.json'),
			'--repo',
			dir.path,
			'--queue',
			dir.file('queue.yaml'),
			'--queue-cli',
			script,
			'--record',
			dir.file('applied.json')
		]);
	}

	/** The queue CLI calls of the last run, in order, each its arguments joined by `|`. */
	private static function calls(dir: TempDir): Array<String> {
		return File.getContent(dir.file('calls.txt')).trim().split('\n');
	}

	/** The ids of the recorded parts that carry `duty`. */
	private static function owing(dir: TempDir, duty: String = DUTY): Array<String> {
		final record: String = File.getContent(dir.file('applied.json'));
		return [ for (task in SplitLinesJsonParser.parse(record).tasks) if (task.onEndTellParent == duty) task.id ];
	}

	private static function part(id: String, more: String = ''): String {
		return '{"id": "$id", "difficulty": 4, "touches": ["src/A.hx"], "text": "part"$more}';
	}

	private static function queue(owed: Bool = true): String {
		final own: Array<String> = owed ? ['    priority: urgent', '    on_end_tell_parent: "$DUTY"'] : [];
		return ['tasks:', '  - id: PAR-1', '    status: running']
			.concat(own)
			.concat([
				'    difficulty: 9',
				'    touches: [ src/A.hx ]',
				'    text: |-',
				'      the parent',
				'  - id: LATER-1',
				'    status: pending',
				'    difficulty: 3',
				'    touches: [ src/B.hx ]',
				'    text: |-',
				'      a later line',
				'  - id: HUMAN-1',
				'    status: awaiting',
				'    priority: low',
				'  - id: ENDED-1',
				'    status: done',
				'    priority: low',
				''
			])
			.join('\n');
	}

	/** The one file the parts touch. */
	private static function tree(dir: TempDir): Void {
		FileSystem.createDirectory(dir.file('src'));
		File.saveContent(dir.file('src/A.hx'), '');
	}

	/** What the command prints for `list`. */
	private static function printed(dir: TempDir, list: Array<String>, refuse: String = 'none'): String {
		return CliFixture.captureStdout(() -> apply(dir, list, refuse)).trim();
	}

}
