package unit.dev;

import dev.SiblingApply;
import devkit.Cmd.cmd;
import haxe.DynamicAccess;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * `dev sibling-apply`: a scratch git tree stands for the external tree, with `a.txt` and `c.txt` committed; the backup and
 * the logs are scratch directories beside it.
 */
@:nullSafety(Strict) final class SiblingApplyTest extends Test {

	private static final REPORT: String = '## Files changed\n\n## Fixes by rule\n\n## Time and memory\n\n## Failures\n\n## For the user\n';
	private static final BOUNDS: RunBounds = { idle: 0, cap: 10000 };
	private static final COPY_ERROR: String = 'no space left on device';

	@:pin('control')
	@:killer('M-SIBLING-APPLY-HEAD-UNRECORDED')
	public function testPrepareCopiesTheTreeButItsGitAndRecordsItsHead(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			final end: StepEnd = SiblingApply.prepare(places);
			utest.Assert.equals(SiblingExit.Done, end.exit);
			utest.Assert.equals(places.target, end.said);
			utest.Assert.equals('old', File.getContent('${places.backup}/tree/a.txt'));
			utest.Assert.isFalse(FileSystem.exists('${places.backup}/tree/.git'));
			utest.Assert.equals(head(places.target), File.getContent('${places.logs}/${SiblingApply.HEAD}').trim());
			utest.Assert.same([SiblingApply.HEAD], FileSystem.readDirectory(places.logs));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-BACKUP-OVERWRITTEN')
	public function testPrepareRefusesWhileABackupOfAnEarlierApplyStands(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			File.saveContent('${places.target}/a.txt', 'half-applied');
			refused(SiblingApply.prepare(places), 'a backup of an earlier apply stands');
			utest.Assert.equals('old', File.getContent('${places.backup}/tree/a.txt'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-ANY-GIT-DIR')
	public function testPrepareRefusesADirectoryBelowTheGitRoot(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			FileSystem.createDirectory('${places.target}/sub');
			refused(SiblingApply.prepare(elsewhere(places, '${places.target}/sub')), 'is not the root of a git tree');
			utest.Assert.isFalse(FileSystem.exists(places.backup));
		});
	}

	public function testPrepareRefusesAPathThatIsNoDirectoryNoGitTreeOrHasNoCommit(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			refused(SiblingApply.prepare(elsewhere(places, dir.file('missing'))), 'is not a directory');
			refused(SiblingApply.prepare(elsewhere(places, '${places.target}/a.txt')), 'is not a directory');
			final plain: String = dir.file('plain');
			FileSystem.createDirectory(plain);
			refused(SiblingApply.prepare(elsewhere(places, plain)), 'is not the root of a git tree');
			final empty: String = dir.file('empty');
			FileSystem.createDirectory(empty);
			cmd('git -C $empty init -q').check();
			refused(SiblingApply.prepare(elsewhere(places, empty)), 'has no HEAD');
			utest.Assert.isFalse(FileSystem.exists(places.backup));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-UNBACKED-RUN')
	public function testRunRefusesATreeNoBackupCovers(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'printf ran > ran.txt');
			refused(SiblingApply.run(places, BOUNDS, null), 'a run never starts unbacked');
			utest.Assert.isFalse(FileSystem.exists('${places.target}/ran.txt'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-EXIT-AS-KILL')
	public function testRunKeepsTheOutputAndWhatChangedAndReadsTheCommandsOwnExitAsAReading(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(
				dir,
				'echo said; echo oops >&2; echo "p=$${APQ_ORACLE_PARALLEL-unset}"; printf new > a.txt; printf x > b.txt; rm -f c.txt; '
				+ 'exit 3'
			);
			final end: StepEnd = SiblingApply.run(places, BOUNDS, '2');
			utest.Assert.equals(SiblingExit.Done, end.exit);
			utest.Assert.isTrue(end.said.startsWith('exit: 3 after '), end.said);
			utest.Assert.equals('said\np=2\n', File.getContent('${places.logs}/run-1/out.log'));
			utest.Assert.equals('oops\n', File.getContent('${places.logs}/run-1/err.log'));
			final run: String = File.getContent('${places.logs}/run-1/run.txt');
			utest.Assert.isTrue(run.contains('\nexit: 3\n'), run);
			utest.Assert.isTrue(run.contains('\nthreads: 2\n'), run);
			utest.Assert.equals('changed a.txt\nremoved c.txt\nadded b.txt\n', File.getContent('${places.logs}/${SiblingApply.CHANGED}'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-KILL-AS-END')
	public function testARunThatStallsOrOutlivesItsCapIsKilledAndSaidSo(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'sleep 5');
			final stalled: StepEnd = SiblingApply.run(places, { idle: 300, cap: 10000 }, null);
			utest.Assert.equals(SiblingExit.Killed, stalled.exit);
			utest.Assert.isTrue(stalled.said.startsWith('killed: ') && !stalled.said.contains('no cause'), stalled.said);
			utest.Assert.isTrue(File.getContent('${places.logs}/run-1/run.txt').contains('\nkilled: '));
			utest.Assert.equals(SiblingExit.Killed, SiblingApply.run(places, { idle: 0, cap: 300 }, null).exit);
			utest.Assert.isTrue(File.getContent('${places.logs}/run-2/run.txt').contains('\nkilled: '));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-CHANGES-BLIND')
	public function testChangesNamesEveryChangedAddedAndRemovedFileButTheGitDirectory(): Void {
		TempDir.with(dir -> {
			final before: String = dir.file('before');
			final after: String = dir.file('after');
			for (root in [before, after]) FileSystem.createDirectory('$root/.git');
			File.saveContent('$before/same.txt', 's');
			File.saveContent('$after/same.txt', 's');
			File.saveContent('$before/edit.txt', 'a');
			File.saveContent('$after/edit.txt', 'b');
			File.saveContent('$before/gone.txt', 'g');
			File.saveContent('$after/new.txt', 'n');
			File.saveContent('$after/.git/index', 'i');
			utest.Assert.same(['changed edit.txt', 'removed gone.txt', 'added new.txt'], SiblingApply.changes(before, after));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-RESTORE-SKIPPED')
	public function testARestorePutsTheBackupBackAndKeepsTheHalfAppliedTreeAside(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			halfApply(places);
			final end: StepEnd = SiblingApply.restore(places);
			utest.Assert.equals(SiblingExit.Done, end.exit);
			utest.Assert.isTrue(end.said.endsWith('the command runs once more'), end.said);
			utest.Assert.equals('old', File.getContent('${places.target}/a.txt'));
			utest.Assert.isTrue(FileSystem.exists('${places.target}/c.txt'));
			utest.Assert.isFalse(FileSystem.exists('${places.target}/b.txt'));
			utest.Assert.equals(head(places.target), File.getContent('${places.logs}/${SiblingApply.HEAD}').trim());
			utest.Assert.equals('half', File.getContent('${places.backup}/aside-1/a.txt'));
			utest.Assert.isTrue(File.getContent('${places.logs}/aside-1.txt').contains('changed a.txt'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-ENDLESS-RETRY')
	public function testTheRestoreAfterAKilledRetryGivesUp(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			halfApply(places);
			utest.Assert.equals(SiblingExit.Done, SiblingApply.restore(places).exit);
			utest.Assert.isFalse(FileSystem.exists('${places.logs}/${SiblingApply.GAVE_UP}'));
			halfApply(places);
			final end: StepEnd = SiblingApply.restore(places);
			utest.Assert.equals(SiblingExit.GaveUp, end.exit);
			utest.Assert.isTrue(end.said.endsWith('no further run'), end.said);
			utest.Assert.equals('old', File.getContent('${places.target}/a.txt'));
			utest.Assert.isTrue(File.getContent('${places.logs}/${SiblingApply.GAVE_UP}').contains('did not end by itself 2 times'));
		});
	}

	public function testARestoreWithoutABackupIsRefused(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			halfApply(places);
			refused(SiblingApply.restore(places), 'nothing to restore from');
			utest.Assert.equals('half', File.getContent('${places.target}/a.txt'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-SHAPE-BLIND')
	public function testCheckWantsEverySectionOfTheReport(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			utest.Assert.equals(SiblingExit.ReportShape, SiblingApply.check(places).exit);
			File.saveContent('${places.logs}/${SiblingApply.REPORT}', REPORT.replace('## Failures\n', ''));
			final short: StepEnd = SiblingApply.check(places);
			utest.Assert.equals(SiblingExit.ReportShape, short.exit);
			utest.Assert.isTrue(short.said.endsWith('lacks ## Failures'), short.said);
			File.saveContent('${places.logs}/${SiblingApply.REPORT}', REPORT);
			final whole: StepEnd = SiblingApply.check(places);
			utest.Assert.equals(SiblingExit.Done, whole.exit);
			utest.Assert.isTrue(whole.said.startsWith('report shape OK'), whole.said);
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-HEAD-BLIND')
	public function testCheckRefusesACommitMadeInTheTreeDuringTheApply(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			File.saveContent('${places.logs}/${SiblingApply.REPORT}', REPORT);
			final started: String = head(places.target);
			commit(places.target, 'moved');
			final end: StepEnd = SiblingApply.check(places);
			utest.Assert.equals(SiblingExit.HeadMoved, end.exit);
			utest.Assert.isTrue(end.said.endsWith('the apply started at $started'), end.said);
		});
	}

	public function testCheckRefusesAnUnrecordedHeadAndATreeWithNoHead(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			File.saveContent('${places.logs}/${SiblingApply.REPORT}', REPORT);
			FileSystem.deleteFile('${places.logs}/${SiblingApply.HEAD}');
			final unrecorded: StepEnd = SiblingApply.check(places);
			utest.Assert.equals(SiblingExit.HeadMoved, unrecorded.exit);
			utest.Assert.isTrue(unrecorded.said.endsWith('an unrecorded HEAD'), unrecorded.said);
			final plain: String = dir.file('plain');
			FileSystem.createDirectory(plain);
			utest.Assert.equals(SiblingExit.HeadMoved, SiblingApply.check(elsewhere(places, plain)).exit);
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-TWO-TREES')
	public function testTheLineNamesItsTreeByItsOneAbsoluteTouchesEntryAndItsCommandBySweep(): Void {
		final line: (String, String) -> String = (touches, sweep) ->
			'tasks:\n  - id: A\n    status: running\n    owner: tree\n    touches: [ $touches ]\n$sweep    text: |-\n      apply\n';
		switch placesOf(line('/x/tree, docs/a.md', '    sweep: apq fmt --list src\n')) {
			case Fit(places):
				utest.Assert.equals('/x/tree', places.target);
				utest.Assert.equals('apq fmt --list src', places.command);
				utest.Assert.equals('/repo/bin/apq.js', places.engine);
				utest.Assert.equals('/repo/.claude/backups/slice-logs/A', places.logs);
				utest.Assert.equals('/repo/.claude/backups/sibling-apply/A', places.backup);
			case Unfit(why):
				utest.Assert.fail(why);
		}
		utest.Assert.same(
			Unfit('line A names 2 absolute touches entries: the tree it applies to is exactly one'),
			placesOf(line('/x/tree, /y/tree', '    sweep: apq fmt --list src\n'))
		);
		utest.Assert.same(Unfit('line A has no sweep: command to apply'), placesOf(line('/x/tree', '')));
	}

	public function testStepRunsTheModeTheArgvNamesOnTheLineItNames(): Void {
		TempDir.with(dir -> {
			final target: String = scene(dir, 'true').target;
			final queue: String = dir.file('queue.yaml');
			File.saveContent(
				queue,
				'tasks:\n  - id: A\n    status: running\n    owner: tree\n    touches: [ $target ]\n    sweep: "true"\n'
				+ '  - id: B\n    status: running\n    owner: tree\n    touches: [ $target ]\n'
			);
			final at: Array<String> = ['--repo', dir.path, '--queue', queue];
			utest.Assert.equals(0, SiblingApply.main(['prepare', 'A'].concat(at)));
			utest.Assert.equals('old', File.getContent('${dir.path}/.claude/backups/sibling-apply/A/tree/a.txt'));
			refused(SiblingApply.step(['prepare', 'B'].concat(at)), 'has no sweep');
			refused(SiblingApply.step(['prepare', 'C'].concat(at)), 'no line C');
			refused(SiblingApply.step(['prepare', 'A', '--repo', dir.path, '--queue', dir.file('none.yaml')]), 'no queue file');
			utest.Assert.raises(() -> SiblingApply.step(['bogus', 'A'].concat(at)), devkit.Args.UsageError);
			utest.Assert.raises(() -> SiblingApply.step(['run', 'A', '--idle', '0'].concat(at)), devkit.Args.UsageError);
			utest.Assert.raises(() -> SiblingApply.step(['run', 'A', '--cap', 'x'].concat(at)), devkit.Args.UsageError);
			final env: DynamicAccess<String> = js.Node.process.env;
			final lease: Null<String> = env['WF_THREADS'];
			env['WF_THREADS'] = '3';
			final end: StepEnd = SiblingApply.step(['run', 'A', '--idle', '7', '--cap', '900'].concat(at));
			if (lease == null)
				env.remove('WF_THREADS')
			else
				env['WF_THREADS'] = lease;
			utest.Assert.equals(SiblingExit.Done, end.exit);
			final run: String = File.getContent('${dir.path}/.claude/backups/slice-logs/A/run-1/run.txt');
			for (row in ['threads: 3', 'idle limit seconds: 7', 'cap seconds: 900']) utest.Assert.isTrue(run.contains('\n$row\n'), run);
			utest.Assert.equals(SiblingExit.Done, SiblingApply.step(['run', 'A'].concat(at)).exit);
			final defaults: String = File.getContent('${dir.path}/.claude/backups/slice-logs/A/run-2/run.txt');
			for (row in ['idle limit seconds: 2700', 'cap seconds: 14400']) utest.Assert.isTrue(defaults.contains('\n$row\n'), defaults);
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-MAIN-EXIT-LOST')
	public function testMainExitsWithTheStatusTheStepAnswered(): Void {
		TempDir.with(dir -> {
			final queue: String = dir.file('queue.yaml');
			File.saveContent(queue, 'tasks:\n');
			utest.Assert.equals((SiblingExit.Refused: Int), SiblingApply.main(['prepare', 'A', '--repo', dir.path, '--queue', queue]));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-PARTIAL-TRUSTED')
	public function testAFailedCopyLeavesNoBackupSoRunAndRestoreRefuseAndASecondPrepareWorks(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			whileCopiesFail(dir, () -> refused(SiblingApply.prepare(places), 'so no backup stands: $COPY_ERROR'));
			utest.Assert.isFalse(FileSystem.exists('${places.backup}/${SiblingApply.TREE}'));
			refused(SiblingApply.run(places, BOUNDS, null), 'a run never starts unbacked');
			refused(SiblingApply.restore(places), 'nothing to restore from');
			utest.Assert.equals('old', File.getContent('${places.target}/a.txt'));
			utest.Assert.equals(SiblingExit.Done, SiblingApply.prepare(places).exit);
			utest.Assert.equals('old', File.getContent('${places.backup}/${SiblingApply.TREE}/a.txt'));
			utest.Assert.equals('kept', File.getContent('${places.backup}/${SiblingApply.TREE}/c.txt'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-STALE-LOGS')
	public function testPrepareSetsTheLogsOfAnEarlierApplyOfTheLineAside(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = scene(dir, 'true');
			FileSystem.createDirectory(places.logs);
			File.saveContent('${places.logs}/${SiblingApply.GAVE_UP}', 'gave up');
			File.saveContent('${places.logs}/${SiblingApply.REPORT}', 'old report');
			utest.Assert.equals(SiblingExit.Done, SiblingApply.prepare(places).exit);
			final earlier: String = '${places.logs}/${SiblingApply.EARLIER}';
			utest.Assert.same([SiblingApply.EARLIER, SiblingApply.HEAD], sorted(FileSystem.readDirectory(places.logs)));
			utest.Assert.equals('gave up', File.getContent('$earlier/apply-1/${SiblingApply.GAVE_UP}'));
			utest.Assert.equals('old report', File.getContent('$earlier/apply-1/${SiblingApply.REPORT}'));
			cmd('rm -rf ${places.backup}').check();
			File.saveContent('${places.logs}/${SiblingApply.GAVE_UP}', 'gave up again');
			utest.Assert.equals(SiblingExit.Done, SiblingApply.prepare(places).exit);
			utest.Assert.equals('gave up', File.getContent('$earlier/apply-1/${SiblingApply.GAVE_UP}'));
			utest.Assert.equals('gave up again', File.getContent('$earlier/apply-2/${SiblingApply.GAVE_UP}'));
			utest.Assert.isFalse(FileSystem.exists('${places.logs}/${SiblingApply.GAVE_UP}'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-SIGNAL-AS-END')
	public function testASweepASignalEndedIsAKillThatNamesTheSignal(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'printf new > a.txt; kill -9 $$$$');
			final end: StepEnd = SiblingApply.run(places, BOUNDS, null);
			utest.Assert.equals(SiblingExit.Killed, end.exit);
			utest.Assert.isTrue(end.said.startsWith('killed: signal 9, exit 137 after '), end.said);
			utest.Assert.isTrue(File.getContent('${places.logs}/run-1/run.txt').contains('\nkilled: signal 9, exit 137\n'));
			utest.Assert.equals('changed a.txt\n', File.getContent('${places.logs}/${SiblingApply.CHANGED}'));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-LINK-FOLLOWED')
	public function testChangesComparesASymlinkByItsTargetAndNeverFollowsIt(): Void {
		TempDir.with(dir -> {
			final before: String = dir.file('before');
			final after: String = dir.file('after');
			for (root in [before, after]) {
				FileSystem.createDirectory('$root/.git');
				js.node.Fs.symlinkSync('nowhere', '$root/dangling');
				js.node.Fs.symlinkSync('.', '$root/loop');
			}
			js.node.Fs.symlinkSync('one', '$before/moved');
			js.node.Fs.symlinkSync('two', '$after/moved');
			File.saveContent('$before/kind.txt', 'k');
			js.node.Fs.symlinkSync('dangling', '$after/kind.txt');
			js.node.Fs.symlinkSync('nowhere', '$before/back.txt');
			File.saveContent('$after/back.txt', 'b');
			utest.Assert.same(['changed back.txt', 'changed kind.txt', 'changed moved'], SiblingApply.changes(before, after));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-OWNERLESS-LINE')
	public function testALineWithNoOwnerIsUnfitSoTwoLinesOnOneTreeNeverRunTogether(): Void {
		utest.Assert.same(
			Unfit('line A has no owner: naming its tree, so a second line on the same tree could run beside it'),
			placesOf('tasks:\n  - id: A\n    status: running\n    touches: [ /x/tree ]\n    sweep: apq fmt --list src\n')
		);
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-LIMIT-PREFIX')
	public function testALimitIsAWholeNumberOfSecondsWithNoUnit(): Void {
		TempDir.with(dir -> {
			final at: Array<String> = ['--repo', dir.path, '--queue', dir.file('none.yaml')];
			refused(SiblingApply.step(['run', 'A', '--idle', '45'].concat(at)), 'no queue file');
			for (limit in ['45m', '7.5', '1e3'])
				utest.Assert.raises(() -> SiblingApply.step(['run', 'A', '--idle', limit].concat(at)), devkit.Args.UsageError);
		});
	}

	public function testChangesWalksIntoDirectoriesAndListsEveryPathInOrder(): Void {
		TempDir.with(dir -> {
			final before: String = dir.file('before');
			final after: String = dir.file('after');
			for (root in [before, after]) FileSystem.createDirectory('$root/sub');
			File.saveContent('$before/sub/deep.txt', 'a');
			File.saveContent('$after/sub/deep.txt', 'b');
			File.saveContent('$before/sub-a.txt', 'x');
			File.saveContent('$before/sub.txt', 'y');
			File.saveContent('$after/sub/new.txt', 'n');
			utest.Assert.same([
				'removed sub-a.txt',
				'removed sub.txt',
				'changed sub/deep.txt',
				'added sub/new.txt'
			], SiblingApply.changes(before, after));
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-SIGNAL-RANGE')
	public function testAStatusOfTheCommandItselfIsAReadingEvenAtTheSignalBase(): Void {
		for (status in [128, 160, 255]) TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'exit $status');
			final end: StepEnd = SiblingApply.run(places, BOUNDS, null);
			utest.Assert.equals(SiblingExit.Done, end.exit);
			utest.Assert.isTrue(end.said.startsWith('exit: $status after '), end.said);
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-ASIDE-IGNORED')
	public function testPrepareRefusesABackupDirectoryWhoseAsideTreesStayAndNamesTheDirectory(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'true');
			halfApply(places);
			utest.Assert.equals(SiblingExit.Done, SiblingApply.restore(places).exit);
			cmd('rm -rf ${places.backup}/${SiblingApply.TREE}').check();
			final end: StepEnd = SiblingApply.prepare(places);
			refused(end, 'stands in ${places.backup}: ');
			utest.Assert.isTrue(end.said.contains('move that whole directory away'), end.said);
		});
	}

	public function testTheHighestSignalNumberStillReadsAsAKill(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'kill -31 $$$$');
			final end: StepEnd = SiblingApply.run(places, BOUNDS, null);
			utest.Assert.equals(SiblingExit.Killed, end.exit);
			utest.Assert.isTrue(end.said.startsWith('killed: signal 31, exit 159 after '), end.said);
		});
	}

	@:pin('control')
	@:killer('M-SIBLING-APPLY-THREADS-INHERITED')
	public function testTheGrantSizesTheOracleAndNoGrantRemovesAnInheritedCount(): Void {
		TempDir.with(dir -> {
			final places: ApplyPlaces = prepared(dir, 'echo "p=$${APQ_ORACLE_PARALLEL-unset}"');
			final env: DynamicAccess<String> = js.Node.process.env;
			final inherited: Null<String> = env['APQ_ORACLE_PARALLEL'];
			env['APQ_ORACLE_PARALLEL'] = '9';
			final ends: Array<StepEnd> = [ for (threads in ['2', '', null]) SiblingApply.run(places, BOUNDS, threads) ];
			if (inherited == null)
				env.remove('APQ_ORACLE_PARALLEL')
			else
				env['APQ_ORACLE_PARALLEL'] = inherited;
			for (end in ends) utest.Assert.equals(SiblingExit.Done, end.exit);
			final seen: Array<String> = [ for (n in 1...4) File.getContent('${places.logs}/run-$n/out.log') ];
			utest.Assert.same(['p=2\n', 'p=unset\n', 'p=unset\n'], seen);
		});
	}

	/** A scratch git tree `target` with `a.txt` and `c.txt` committed, and the places of an apply of `command` to it. */
	private static function scene(dir: TempDir, command: String): ApplyPlaces {
		final target: String = dir.file('target');
		FileSystem.createDirectory(target);
		File.saveContent('$target/a.txt', 'old');
		File.saveContent('$target/c.txt', 'kept');
		cmd('git -C $target init -q').check();
		cmd('git -C $target add -A').check();
		commit(target, 'init');
		return {
			target: target,
			command: command,
			engine: dir.file('apq.js'),
			logs: dir.file('logs'),
			backup: dir.file('backup')
		};
	}

	/** The scene with its backup taken. */
	private static function prepared(dir: TempDir, command: String): ApplyPlaces {
		final places: ApplyPlaces = scene(dir, command);
		utest.Assert.equals(SiblingExit.Done, SiblingApply.prepare(places).exit);
		return places;
	}

	private static function elsewhere(places: ApplyPlaces, target: String): ApplyPlaces {
		return {
			target: target,
			command: places.command,
			engine: places.engine,
			logs: places.logs,
			backup: places.backup
		};
	}

	private static function refused(end: StepEnd, why: String): Void {
		utest.Assert.equals(SiblingExit.Refused, end.exit);
		utest.Assert.isTrue(end.said.startsWith('refused: ') && end.said.contains(why), end.said);
	}

	private static function commit(target: String, message: String): Void {
		cmd('git -C $target -c user.email=t@t -c user.name=t -c commit.gpgsign=false commit -q --allow-empty -m $message').check();
	}

	private static function head(target: String): String {
		return cmd('git -C $target rev-parse HEAD').check().out.trim();
	}

	/** What a killed run leaves: `a.txt` rewritten, `b.txt` added, `c.txt` removed. */
	private static function halfApply(places: ApplyPlaces): Void {
		File.saveContent('${places.target}/a.txt', 'half');
		File.saveContent('${places.target}/b.txt', 'new');
		FileSystem.deleteFile('${places.target}/c.txt');
	}

	private static function placesOf(queue: String): LinePlaces {
		final line: Null<dev.QueueFile.QueueLine> = dev.QueueFile.find(queue, 'A');
		return line == null ? Unfit('no line A') : SiblingApply.placesOf(line, '/repo');
	}

	private static function sorted(names: Array<String>): Array<String> {
		names.sort(anyparse.util.Compare.compareString);
		return names;
	}

	/**
	 * `body` with an `rsync` first on PATH that writes a half of `a.txt` and fails: a file the copy may not read stops no copy
	 * of a root user, and this suite runs as root too.
	 */
	private static function whileCopiesFail(dir: TempDir, body: () -> Void): Void {
		final bin: String = dir.file('bin');
		final rsync: String = '$bin/rsync';
		FileSystem.createDirectory(bin);
		File.saveContent(rsync, '#!/bin/sh\nfor dest; do :; done\nprintf ol > "$$dest/a.txt"\necho "$COPY_ERROR" >&2\nexit 23\n');
		cmd('chmod +x $rsync').check();
		CliFixture.withEnv('PATH', '$bin:${Sys.getEnv('PATH') ?? ''}', body);
	}

}
