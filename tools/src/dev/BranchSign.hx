package dev;

import sys.FileSystem;
import sys.io.File;

/**
 * The one answer to "how does a long command inside a gate row show the watch of its branch that it still moves": it rewrites
 * the branch's progress file (`GateTree.branchProgress`) with the row and the step it stands at, so the limit of the row
 * (`BranchWatch`) measures silence and not the length of the command, and a cut names the step.
 */
@:nullSafety(Strict) final class BranchSign {

	private final _file: String;
	private final _row: String;

	/** The sign of the row `row` in the branch whose progress file is `file`. */
	public function new(file: String, row: String) {
		_file = file;
		_row = row;
	}

	/** Say that the row stands at `step`. */
	public function at(step: String): Void {
		File.saveContent(_file, '$_row: $step');
	}

	/**
	 * What to call while a command runs whose processes rewrite `files` as they move: each call passes on the text of the file
	 * changed last, and says nothing when none changed since the call before, so a command that stands is silent here too.
	 */
	public function follow(files: Array<String>): () -> Void {
		var seen: Float = 0;
		return () -> {
			var moved: Null<String> = null;
			for (file in files) if (FileSystem.exists(file)) {
				final changed: Float = FileSystem.stat(file).mtime.getTime();
				if (changed > seen) {
					seen = changed;
					moved = file;
				}
			}
			if (moved != null) at(File.getContent(moved));
		};
	}

}
