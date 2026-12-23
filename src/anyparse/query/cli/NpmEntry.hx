package anyparse.query.cli;

import js.Node;
import js.node.Path;
import js.node.Process;

/**
 * The `bin` entry of the npm package (`package.json`), built as `bin/apq-npm.js`: it hands the call to the code-cache
 * launcher (`CodeCacheLauncher`) and the engine shipped beside it, in this one process. npm makes the command of each
 * platform from the entry's `#!` line, so no shell script stands between a caller and node.
 */
@:nullSafety(Strict) final class NpmEntry {

	public static function main(): Void {
		final process: Process = Node.process;
		process.argv = launcherArgv(process.argv, Node.__dirname);
		Node.require(process.argv[1]);
	}

	/**
	 * The argv the launcher reads for the call `argv` of an entry in `dir`: the launcher and the engine beside it, then the
	 * caller's own arguments.
	 */
	public static function launcherArgv(argv: Array<String>, dir: String): Array<String> {
		return [argv[0], Path.join(dir, 'apq-launch.js'), Path.join(dir, 'apq.js')].concat(argv.slice(2));
	}

}
