package unit;

import devkit.Command;
import devkit.Result;
import devkit.TempDir;
import sys.io.File;
import testkit.TestRegistry;
import utest.Assert;
import utest.Test;

using StringTools;

/** The file a runner leaves its classes' timings in (`APQ_TEST_TIMING`) is its own: written once, as its report ends. */
@:nullSafety(Strict) final class RunnerTimingTest extends Test {

	private static final TIMING: String = 'APQ_TEST_TIMING';

	/** Every test sees no such file: a runner it starts would write its rows there while this one still runs. */
	public function testChildrenDoNotInheritTheFile(): Void {
		Assert.equals('', Sys.getEnv(TIMING) ?? '');
	}

	@:pin('control')
	@:killer('M-RUNNER-TIMING-INHERITED')
	public function testATimedRunLeavesItsRowsAndHidesTheFileFromItsTests(): Void {
		TempDir.with(dir -> {
			final file: String = dir.file('timing');
			final ran: Result = Command.of([js.Node.process.execPath, js.Node.__filename])
				.env('APQ_TEST', 'test:unit.RunnerTimingTest.testChildren')
				.env(TIMING, file)
				.run();
			Assert.equals(0, ran.status, ran.out + ran.err);
			Assert.isTrue(File.getContent(file).rtrim().endsWith('\t1\tunit.RunnerTimingTest'), File.getContent(file));
		});
	}

	/** The listing a shard plan reads names the registered classes in their order, each with the number of tests a run of it runs. */
	@:pin('control')
	@:killer('M-RUNNER-LIST-WITHOUT-COUNTS')
	public function testTheListingCountsTheTestsOfEachClass(): Void {
		final rows: Array<Array<String>> = Command.of([js.Node.process.execPath, js.Node.__filename, '--list-classes', '--with-tests'])
			.lines()
			.map(row -> row.split('\t'));
		Assert.same(TestRegistry.classNames(), rows.map(row -> row[0]));
		TempDir.with(dir -> {
			final file: String = dir.file('timing');
			final cls: String = 'unit.dev.ShardPlanTest';
			final ran: Result = Command.of([js.Node.process.execPath, js.Node.__filename])
				.env('APQ_TEST', cls)
				.env(TIMING, file)
				.run();
			Assert.equals(0, ran.status, ran.out + ran.err);
			final row: Array<String> = File.getContent(file).rtrim().split('\t').slice(1);
			Assert.same([[cls, row[0]]], rows.filter(listed -> listed[0] == cls));
		});
	}

}
