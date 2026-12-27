package anyparse.query;

#if (sys || nodejs)
import haxe.Exception;

/**
 * The one answer to "was this file written at or after a moment?": the moment is a stamp the file system gave (`mark`),
 * never a reading of the process's clock. A system may stamp files by a clock that lags the exact one by up to a tick, so
 * a file written just after a reading can carry a stamp before it; while the clock is not set back, a later write never
 * carries one before an earlier write's.
 *
 * Two file systems of one machine stamp by one clock, each in a unit of its own, which `writtenSince` allows for. A server
 * that stamps its own files has a clock of its own.
 */
@:nullSafety(Strict) final class FileClock {

	/** The coarsest unit a file system keeps a stamp in (FAT's two seconds), in milliseconds. */
	private static inline final COARSEST_UNIT: Float = 2000;

	/** The coarsest unit finer than a second a file system keeps a stamp in (exFAT's), in milliseconds. */
	private static inline final COARSEST_FINE_UNIT: Float = 10;

	private static inline final MS_PER_SECOND: Float = 1000;

	/**
	 * This moment as files are stamped, in milliseconds: the stamp of the file at `path`, written anew for it. The file is
	 * closed before its stamp is read, since a system may settle a stamp only then. Throws when it cannot be written.
	 */
	public static function mark(path: String): Float {
		// one byte, not none: emptying a file already empty need not stamp it
		sys.io.File.saveContent(path, '\n');
		return sys.FileSystem.stat(path).mtime.getTime();
	}

	/**
	 * Whether `file` was written at or after `moment` (`mark`); true when it cannot be told. A file system rounds a stamp down
	 * to the unit it keeps, so a stamp counts from the start of the unit `moment` lies in: the coarsest one for a stamp of
	 * whole seconds, the coarsest finer than a second for any other.
	 */
	public static function writtenSince(file: String, moment: Float): Bool {
		final stamp: Null<Float> = try sys.FileSystem.stat(file).mtime.getTime() catch (exception: Exception) null;
		if (stamp == null) return true;
		final whole: Bool = stamp % MS_PER_SECOND == 0;
		final unit: Float = whole ? COARSEST_UNIT : COARSEST_FINE_UNIT;
		return stamp >= Math.ffloor(moment / unit) * unit;
	}

}
#end
