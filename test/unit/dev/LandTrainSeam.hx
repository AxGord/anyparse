package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.LandTrain;
import haxe.io.Path;
import js.node.ChildProcess;
import sys.FileSystem;
import sys.io.File;

/** The one stand-in of the other processes the land train's tests meet: a landing in flight and a commit that waits. */
@:nullSafety(Strict) final class LandTrainSeam {

	/** How many tenths of a second a process of `until` waits for its file, so that no failed test leaves one behind. */
	private static inline final TENTHS: Int = 600;

	/** The pid of a process that runs until `file` exists. */
	public static function until(file: String): Int {
		final wait: String = 'i=0; while [ ! -e "$0" ] && [ $$i -lt $TENTHS ]; do sleep 0.1; i=$$((i+1)); done';
		return ChildProcess.spawn('sh', ['-c', wait, file], { stdio: 'ignore' }).pid;
	}

	/** The record of a landing of `slice` by the process `pid`, opened `age` milliseconds ago and standing on the commit `stands`. */
	public static function landing(
		train: LandTrain, slice: String, pid: Int, state: LandState = Open, age: Float = 0, stands: String = 'base'
	): Void {
		plant(
			train.landings, '$slice-$pid',
			LandRecordWriter.write({
				slice: slice,
				pid: pid,
				opened: Date.now().getTime() - age,
				stands: stands,
				candidate: '$slice-candidate',
				state: state
			}, JsonFormat.instance.compactWriteOptions)
		);
	}

	/** The mark of a commit of `paths` that the process `pid` waits to make. */
	public static function commit(train: LandTrain, paths: String, pid: Int): Void {
		plant(
			train.commits, '$pid',
			WaitingCommitWriter.write({ paths: paths, pid: pid, since: Date.now().getTime() }, JsonFormat.instance.compactWriteOptions)
		);
	}

	private static function plant(dir: String, name: String, text: String): Void {
		FileSystem.createDirectory(dir);
		File.saveContent(Path.join([dir, '$name.json']), text);
	}

}
