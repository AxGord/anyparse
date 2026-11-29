package unit.dev;

import dev.Battery;
import dev.LandFmtRace;
import dev.LandRedOwner;
import dev.RedOnBase;
import sys.io.File;

using StringTools;

/**
 * Who owns a red row of a land's battery (`LandRedOwner`): the branch when every file the row names is in the branch's diff and
 * the row passed on the base, main when the row was red on the base too, undecided otherwise; and the base table the
 * snapshot keeps for that reading.
 */
@:nullSafety(Strict)
final class LandRedOwnerTest extends Test {

	private static final LOG: String = '/logs/battery.log';

	@:pin('control')
	@:killer('M-LAND-RED-OWNER-BRANCH')
	public function testASquashDifferOnABranchFileGreenOnTheBaseIsTheBranchs(): Void {
		final judged: RedOwnership = LandRedOwner.judge(
			squashRedLog('src/X.hx'), LOG, ['src/X.hx', 'b.txt'], tableOf('fmt squash', 'passed')
		);
		Assert.same(['red-owner branch fmt squash files=src/X.hx'], judged.lines);
		final fixes: String = judged.fixes ?? '';
		Assert.stringContains('- fmt squash: squash +1 differ once squashed: fix the writer — files: src/X.hx', fixes);
		Assert.stringContains('log: $LOG', fixes);
	}

	@:pin('control')
	@:killer('M-LAND-RED-OWNER-BASE-RED')
	public function testTheSameSquashRowRedOnTheBaseIsMains(): Void {
		final judged: RedOwnership = LandRedOwner.judge(squashRedLog('src/X.hx'), LOG, ['src/X.hx'], tableOf('fmt squash', 'FAILED'));
		Assert.same(['red-owner main fmt squash'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	@:pin('control')
	@:killer('M-LAND-RED-OWNER-FOREIGN-FILE')
	public function testAFailingTestInAFileOutsideTheDiffIsUndecided(): Void {
		final named: Array<String> = LandRedOwner.testFiles(['unit.OtherTest.testIt', 'unit.OtherTest.testThat']);
		Assert.same(['test/unit/OtherTest.hx'], named);
		final log: String = '=== suite ===\n${LandRedOwner.filesLine(named)}\n\n${tableOf('suite', 'FAILED')}';
		final judged: RedOwnership = LandRedOwner.judge(log, LOG, ['src/X.hx'], tableOf('suite', 'passed'));
		Assert.same(['red-owner unknown suite — not in the branch\'s diff: test/unit/OtherTest.hx'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	/** One red row the branch owns beside one main owns: neither goes to a fix round alone, so the land leaves no fix list. */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-MIXED')
	public function testABranchRowBesideAMainRowLeavesNoFixList(): Void {
		final log: String = squashRedLog('src/X.hx') + tableOf('lint', 'FAILED');
		final judged: RedOwnership = LandRedOwner.judge(
			log, LOG, ['src/X.hx'], tableOf('fmt squash', 'passed') + tableOf('lint', 'FAILED')
		);
		Assert.same(['red-owner branch fmt squash files=src/X.hx', 'red-owner main lint'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	@:pin('control')
	@:killer('M-LAND-RED-OWNER-NO-BASE')
	public function testARowWithNoBaseTableIsUndecided(): Void {
		final judged: RedOwnership = LandRedOwner.judge(squashRedLog('src/X.hx'), LOG, ['src/X.hx'], null);
		Assert.same(['red-owner unknown fmt squash — the base has no kept battery table'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	/**
	 * A failing test in a branch file beside a shard that did not finish is not the whole red: the suite prints no files line, so
	 * the row names no file and stays undecided.
	 */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-PARTIAL-SUITE')
	public function testAFailingBranchTestBesideAShardThatDidNotFinishIsUndecided(): Void {
		final failing: Array<String> = ['unit.BranchTest.testIt'];
		Assert.equals('${LandRedOwner.filesLine(['test/unit/BranchTest.hx'])}\n', LandRedOwner.suiteFilesLine(failing, true));
		final log: String = '=== suite ===\n${LandRedOwner.suiteFilesLine(failing, false)}\n${tableOf('suite', 'FAILED')}';
		final judged: RedOwnership = LandRedOwner.judge(log, LOG, ['test/unit/BranchTest.hx'], tableOf('suite', 'passed'));
		Assert.same(['red-owner unknown suite — the row names no file'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	/** An `fmt --list` line that is no file of the tree drops the whole files line: the rest would read as the whole drift. */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-DROPPED-FMT-LINE')
	public function testAFmtListWithALineOutsideTheTreeNamesNoFile(): Void {
		Assert.equals('${LandRedOwner.filesLine(['src/X.hx'])}\n', LandRedOwner.listedFilesLine('src/X.hx\n'));
		Assert.equals('', LandRedOwner.listedFilesLine('src/X.hx\nfailed to parse lib/Y.hx\n'));
		Assert.equals('', LandRedOwner.listedFilesLine(''));
	}

	/** A suite row whose own re-run on the base found its failing tests red there is main's, whatever the kept table says. */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-ROW-RED-ON-BASE')
	public function testASuiteRowRedOnItsBaseReRunIsMains(): Void {
		final judged: RedOwnership = LandRedOwner.judge(
			suiteRedLog(Red(['unit.BranchTest.testIt'])), LOG, ['test/unit/BranchTest.hx'], tableOf('suite', 'passed')
		);
		Assert.same(['red-owner main suite'], judged.lines);
		Assert.isNull(judged.fixes);
	}

	/** A suite row whose re-run on the base found only some failing tests red there is undecided, with that reading. */
	@:pin('control')
	@:killer('M-LAND-RED-OWNER-ROW-PARTLY')
	public function testASuiteRowPartlyRedOnItsBaseReRunIsUndecided(): Void {
		final judged: RedOwnership = LandRedOwner.judge(
			suiteRedLog(Partly(['unit.BranchTest.testIt'], ['unit.BranchTest.testThat'])), LOG, ['test/unit/BranchTest.hx'],
			tableOf('suite', 'passed')
		);
		Assert.same([
			'red-owner unknown suite — red on base: partly (yes: unit.BranchTest.testIt; no: unit.BranchTest.testThat)'
		], judged.lines);
		Assert.isNull(judged.fixes);
	}

	/** The snapshot keeps the battery's table and a carried snapshot takes it along, so the next land reads its rows back. */
	@:pin('control')
	@:killer('M-BATTERY-CARRY-ROWS')
	public function testTheKeptTableIsReadBackAndCarriedOver(): Void {
		TempDir.with(dir -> {
			LandRedOwner.keepRows(dir.path, 'abc', tableOf('fmt squash', 'passed').trim());
			Battery.carryOver(dir.file('abc'), dir.file('def'), false, true);
			final rows: Array<BatteryRow> = LandFmtRace.rows(File.getContent(dir.file('def${LandRedOwner.ROWS_SUFFIX}')));
			Assert.equals(1, rows.length);
			Assert.equals('fmt squash', rows[0].name);
			Assert.equals(LandFmtRace.PASSED, rows[0].label);
		});
	}

	/** The log of a battery red on the `fmt squash` row alone, whose one new differ is `file`. */
	private static function squashRedLog(file: String): String {
		return '=== fmt squash ===\n+ $file\n${LandRedOwner.filesLine([file])}\n\nbuild (parallel)  passed     49.5s\n'
			+ 'fmt squash        FAILED    133.5s  squash +1 differ once squashed: fix the writer\n';
	}

	/** A battery table line of the row `row`, shown as `label`. */
	private static function tableOf(row: String, label: String): String {
		return '$row  $label      1.0s\n';
	}

	/**
	 * The log of a battery red on the `suite` row alone, failing in `test/unit/BranchTest.hx`, re-run on the base as `answer`.
	 */
	private static function suiteRedLog(answer: OnBase): String {
		final why: String = RedOnBase.reason('the suite is not green', answer);
		return '=== suite ===\n${LandRedOwner.filesLine(['test/unit/BranchTest.hx'])}\n\nsuite  FAILED      1.0s  $why\n';
	}

}
