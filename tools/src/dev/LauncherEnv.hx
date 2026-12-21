package dev;

import anyparse.query.cli.RetiredEnv;
import devkit.Command;
import devkit.Result;
import devkit.TempDir;
import haxe.io.Path;
import sys.FileSystem;

/**
 * The one answer to "under which names do the tools of a checkout read the engine pin and the node flags". A checkout from
 * before the rename to `APQ_` reads the retired `HXQ_` names, so a tool that drives its launcher or its suite sets each knob
 * under both spellings there; a renamed checkout gets the `APQ_` name alone, which its launcher prefers to an inherited
 * retired one.
 */
@:nullSafety(Strict) final class LauncherEnv {

	/** The node flags the probe hands a launcher: only one that reads `APQ_NODE_FLAGS` and answers `--node-flags` prints it back. */
	public static final SENTINEL: String = '--apq-launcher-probe';

	/** The shell the probe runs a launcher with, named by its path because the probe's `PATH` holds nothing. */
	private static final SHELL: String = '/bin/sh';

	/**
	 * Whether the launcher of `tree` reads the `APQ_` names: it must print back the `SENTINEL` handed as `APQ_NODE_FLAGS` when
	 * asked `--node-flags`, which a launcher from after the rename answers with shell builtins alone. The probe runs in `tree`
	 * with an empty `PATH`, so an old launcher can neither run an engine an inherited `HXQ_BIN` pins nor rebuild one.
	 */
	public static function renamed(tree: String): Bool {
		final launcher: String = Path.join([tree, 'bin', 'apq']);
		if (!FileSystem.exists(launcher)) return false;
		final probe: Result = TempDir.with(empty ->
			Command.of([SHELL, launcher, Parity.NODE_FLAGS])
				.at(tree)
				.env('PATH', empty.path)
				.env(LintHeap.NODE_FLAGS_VAR, SENTINEL)
				.timeout(Parity.TIMEOUT_MS)
				.run()
		);
		return probe.ok && probe.out == '$SENTINEL\n';
	}

	/** The names the tools of a tree read the `APQ_` knob `name` by: `name`, and its retired spelling in a tree from before the rename. */
	public static function names(name: String, renamed: Bool): Array<String> {
		return renamed ? [name] : [name, RetiredEnv.RETIRED_PREFIX + name.substr(RetiredEnv.PREFIX.length)];
	}

	/** `command` with the `APQ_` knob `name` set to `value` under every name the tools of the tree read it by. */
	public static function pin(command: Command, name: String, value: String, renamed: Bool): Command {
		var pinned: Command = command;
		for (spelling in names(name, renamed)) pinned = pinned.env(spelling, value);
		return pinned;
	}

}
