package unit.dev;

import dev.Battery;
import dev.LintScope;
import devkit.Result;
import devkit.StepRecord;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.devkit.DeclaredMemory;

/** The battery's lint and blast rows over a stand-in engine, and the snapshot files they leave and read. */
@:nullSafety(Strict) final class BatteryRowTest extends Test {

	public function testAFailedLintIsRedWithTheDirectoriesItCoveredAndItsError(): Void {
		TempDir.with(dir -> {
			final tree: String = LintStandIn.engine(dir.file('tree'), "echo '[]'; echo 'lint exploded' >&2; exit 2\n");
			var row: Null<StepRecord> = null;
			final said: String = CliFixture.captureStdout(() -> row = LintStandIn.battery(dir, tree, 'lint'));
			Assert.equals('failed', row?.outcome);
			Assert.stringContains('lint of src+test+tools', row?.why ?? '');
			Assert.stringContains('lint exploded', said);
		});
	}

	public function testTheClientsLintIsKeptBesideTheProjects(): Void {
		TempDir.with(dir -> {
			final tree: String = LintStandIn.engine(dir.file('tree'), "echo '[]'\n");
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'lint', { client: dir.file('client') }).outcome);
			Assert.equals('[]\n', File.getContent(dir.file('work/lint-client.json')));
		});
	}

	public function testTheBlastComparesEachLintWithItsOwnFileOfTheBase(): Void {
		TempDir.with(dir -> {
			final tree: String = LintStandIn.engine(dir.file('tree'), 'echo "$$@"\n');
			final names: Array<String> = [LintScope.snapshotName(), LintScope.CLIENT_SNAPSHOT];
			FileSystem.createDirectory(dir.file('cache'));
			for (name in names) File.saveContent(dir.file('cache/b1-$name'), '[]');
			final said: String = CliFixture.captureStdout(
				() -> Assert.equals('passed', LintStandIn.battery(dir, tree, 'blast', { base: 'b1', client: dir.file('client') }).outcome)
			);
			for (name in names) Assert.stringContains('--old ${dir.file('cache/b1-$name')}', said);
		});
	}

	/** Each lint that was read and left its report is kept under its own name; one whose report is gone keeps nothing. */
	public function testASnapshotHoldsTheLintsThatLeftAReport(): Void {
		TempDir.with(dir -> {
			final work: String = dir.file('work');
			final read: Map<String, Int> = ['lint-anyparse' => 1, 'lint-client' => 1];
			final names: Array<String> = [LintScope.snapshotName(), LintScope.CLIENT_SNAPSHOT];
			final keep: String -> Null<String> = head -> Battery.keepSnapshot(dir.path, head, work, read, noSweep);
			FileSystem.createDirectory(work);
			Assert.isNull(keep('gone'));
			for (label in ['anyparse', 'client']) File.saveContent(Path.join([work, 'lint-$label.json']), label);
			Assert.isNull(keep('abc'));
			Assert.same([false, false], names.map(name -> FileSystem.exists(dir.file('gone-$name'))));
			Assert.same(['anyparse', 'client'], names.map(name -> File.getContent(dir.file('abc-$name'))));
		});
	}

	public function testACarriedSnapshotTakesTheFilesTheBaseHas(): Void {
		TempDir.with(dir -> {
			File.saveContent(dir.file('abc-${LintScope.CLIENT_SNAPSHOT}'), 'client');
			Battery.carryOver(dir.file('abc'), dir.file('def'), false, true);
			Assert.equals('client', File.getContent(dir.file('def-${LintScope.CLIENT_SNAPSHOT}')));
			Assert.isFalse(FileSystem.exists(dir.file('def-${LintScope.snapshotName()}')));
		});
	}

	/** An impact run linted the tree itself, so its snapshot takes the base's suite line and never the base's lints. */
	public function testAnImpactRunKeepsItsOwnLintsOverTheBases(): Void {
		TempDir.with(dir -> {
			final own: String = dir.file('def-${LintScope.snapshotName()}');
			File.saveContent(dir.file('abc-${LintScope.snapshotName()}'), 'base');
			File.saveContent(dir.file('abc-suite.txt'), '3 4\n');
			File.saveContent(own, 'own');
			Battery.carryOver(dir.file('abc'), dir.file('def'), false);
			Assert.equals('own', File.getContent(own));
			Assert.equals('3 4\n', File.getContent(dir.file('def-suite.txt')));
		});
	}

	/** Where memory is bounded the oracle row's compiles are bounded as a lint's are, whatever threads the branch holds. */
	@:pin('control')
	@:killer('M-BATTERY-ORACLE-COMPILES-UNBOUNDED')
	public function testTheOracleRowsCompilesAreBoundedWhereMemoryIs(): Void {
		TempDir.with(dir -> {
			final tree: String = LintStandIn.engine(dir.file('tree'), 'echo "$$* compiles=$${APQ_ORACLE_PARALLEL:-free}"\n');
			final logged: Int -> String = mib -> {
				DeclaredMemory.with(mib, () -> LintStandIn.battery(dir, tree, 'oracle'));
				return File.getContent(dir.file('work/oracle.log'));
			};
			CliFixture.withEnv('APQ_ORACLE_PARALLEL', '', () -> {
				final bounded: String = logged(15 * 1024);
				Assert.stringContains('oracle --lang-default', bounded);
				Assert.stringContains('compiles=2', bounded);
				Assert.stringContains('compiles=free', logged(0));
			});
		});
	}

	/** The oracle row stores the typed facts with the verdicts, so the lint after it compiles neither. */
	@:pin('control')
	@:killer('M-BATTERY-ORACLE-STORES-NO-FACTS')
	public function testTheOracleRowStoresTheFactsForTheLint(): Void {
		TempDir.with(dir -> {
			final tree: String = LintStandIn.engine(dir.file('tree'), 'echo "$$*"\n');
			Assert.equals('passed', LintStandIn.battery(dir, tree, 'oracle').outcome);
			Assert.stringContains('--facts src', File.getContent(dir.file('work/oracle.log')));
		});
	}

	private static function noSweep(file: String): Result {
		throw 'no sweep to save to $file';
	}

}
