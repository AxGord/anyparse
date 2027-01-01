package unit.dev;

import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.io.File;

/** The one stand-in of the pool's `wf-run` the land lock's tests take the lock through. */
@:nullSafety(Strict) final class LockRunner {

	/**
	 * A `wf-run` that records its arguments, runs `held` while another holds the lock (a landing's work), then runs the command, runs
	 * `ending` while the command's holder still has the lock, and notes the release.
	 */
	public static function at(dir: TempDir, held: Array<String>, ?ending: Array<String>): String {
		final file: String = Path.join([dir.path, 'wf-run']);
		File.saveContent(file, ['#!/bin/sh', 'echo "$@" > \'${dir.path}/args\'']
			.concat(held)
			.concat(['while [ "$1" != "--" ]; do shift; done', 'shift', '"$@"'])
			.concat(ending ?? [])
			.concat(['echo released > \'${dir.path}/released\''])
			.join('\n')
		+ '\n');
		cmd('chmod +x $file').run().check();
		return file;
	}

}
