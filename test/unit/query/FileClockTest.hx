package unit.query;

import anyparse.query.FileClock;
import unit.cli.CliFixture;

/** `FileClock`: a moment told by the stamp of a file, and which files were written at or after it. */
@:nullSafety(Strict) final class FileClockTest extends Test {

	#if nodejs
	/** A moment in the middle of a second that is the later one of its two-second unit. */
	private static inline final MOMENT: Float = 1700000001500;

	/** One tick of a clock that stamps files, in milliseconds. */
	private static inline final TICK: Float = 4;
	#end

	@:pin('control')
	@:killer('M-FACTS-WRITTEN-DURING')
	@:killer('M-FILE-CLOCK-SAME-TICK')
	public function testAFileStampedInTheMomentsOwnTickWasWrittenSince(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('fileclock', [{ name: 'a.txt', source: 'a' }]);
		Assert.isTrue(stampedSince('$dir/a.txt', MOMENT), 'in the same tick');
		Assert.isTrue(stampedSince('$dir/a.txt', MOMENT + TICK), 'a tick later');
		Assert.isFalse(stampedSince('$dir/a.txt', MOMENT - TICK), 'a tick earlier');
		Assert.isTrue(FileClock.writtenSince('$dir/missing.txt', MOMENT), 'a file with no stamp to read');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('setting a stamp needs the node target');
		#end
	}

	@:pin('control')
	@:killer('M-FILE-CLOCK-WHOLE-SECONDS')
	public function testAStampOfWholeSecondsCountsFromTheStartOfItsUnit(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('fileclock', [{ name: 'a.txt', source: 'a' }]);
		Assert.isTrue(stampedSince('$dir/a.txt', 1700000001000), 'rounded down to its second');
		Assert.isTrue(stampedSince('$dir/a.txt', 1700000000000), 'rounded down to two seconds');
		Assert.isFalse(stampedSince('$dir/a.txt', 1699999999000), 'a unit earlier');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('setting a stamp needs the node target');
		#end
	}

	@:pin('control')
	@:killer('M-FILE-CLOCK-FINE-UNIT')
	public function testAStampFinerThanASecondCountsFromTheStartOfItsUnit(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('fileclock', [{ name: 'a.txt', source: 'a' }]);
		final moment: Float = 1700000001503;
		Assert.isTrue(stampedSince('$dir/a.txt', 1700000001500, moment), 'rounded down to ten milliseconds');
		Assert.isFalse(stampedSince('$dir/a.txt', 1700000001490, moment), 'a unit earlier');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('setting a stamp needs the node target');
		#end
	}

	@:pin('control')
	@:killer('M-FILE-CLOCK-MARK-UNWRITTEN')
	public function testAMomentIsTheStampItsFileGotThen(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('fileclock', [{ name: 'mark', source: '' }]);
		final path: String = '$dir/mark';
		stamp(path, MOMENT);
		final moment: Float = FileClock.mark(path);
		Assert.isTrue(moment > MOMENT, 'the file was written anew');
		Assert.equals(sys.FileSystem.stat(path).mtime.getTime(), moment);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('setting a stamp needs the node target');
		#end
	}

	#if nodejs
	/** Whether `path`, stamped `at`, was written since `moment`. */
	private static function stampedSince(path: String, at: Float, moment: Float = MOMENT): Bool {
		stamp(path, at);
		return FileClock.writtenSince(path, moment);
	}

	private static function stamp(path: String, at: Float): Void {
		js.node.Fs.utimesSync(path, Date.fromTime(at), Date.fromTime(at));
	}
	#end

}
