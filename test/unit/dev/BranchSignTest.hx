package unit.dev;

import dev.BranchSign;
import sys.FileSystem;
import sys.io.File;

/** `dev.BranchSign`: what a branch's progress file is told while a long command runs. */
@:nullSafety(Strict) final class BranchSignTest extends Test {

	/** The newest text of the followed files is passed on under the row, and nothing is said while none of them moves. */
	@:pin('control')
	@:killer('M-BRANCH-SIGN-REPEATS-OLD-NEWS', 'M-BRANCH-SIGN-DROPS-THE-ROW')
	public function testOnlyAMoveOfAFollowedFileIsPassedOn(): Void {
		TempDir.with(dir -> {
			final progress: String = dir.file('progress');
			final first: String = dir.file('shard0');
			final second: String = dir.file('shard1');
			final look: () -> Void = new BranchSign(progress, 'base').follow([first, second]);
			look();
			Assert.isFalse(FileSystem.exists(progress), 'no shard has started a test');
			moved(first, 'unit.A.testOne', 1000);
			moved(second, 'unit.B.testOne', 2000);
			look();
			Assert.equals('base: unit.B.testOne', File.getContent(progress));
			FileSystem.deleteFile(progress);
			look();
			Assert.isFalse(FileSystem.exists(progress), 'nothing moved since');
			moved(first, 'unit.A.testTwo', 3000);
			look();
			Assert.equals('base: unit.A.testTwo', File.getContent(progress));
		});
	}

	/** `file` rewritten with `text`, as if at the time `at`. */
	private static function moved(file: String, text: String, at: Float): Void {
		File.saveContent(file, text);
		js.node.Fs.utimesSync(file, Date.fromTime(at), Date.fromTime(at));
	}

}
