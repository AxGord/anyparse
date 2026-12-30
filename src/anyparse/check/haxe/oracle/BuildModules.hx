package anyparse.check.haxe.oracle;

#if (sys || nodejs)
import sys.FileSystem;
#end
import anyparse.check.LintConfig.OracleConfig;
import anyparse.query.OracleProvider.CompiledSet;
import anyparse.query.OracleProvider.OracleCoverageMemo;
import haxe.io.Path;

/** Which modules the builds the project declares can read: told by their class paths and, in a run that compiles, by what they read. */
@:nullSafety(Strict) final class BuildModules {

	/** What each build read, compiled at the first module no declared class path holds. */
	private final _read: OracleCoverageMemo = { probes: [], usable: null };

	private final _oracles: Array<OracleConfig>;

	/** Whether the builds may be compiled to learn what they read; without it a class path a macro adds is unseen. */
	private final _compiles: Bool;

	public function new(oracles: Array<OracleConfig>, compiles: Bool) {
		_oracles = oracles;
		_compiles = compiles;
	}

	/** `OracleProvider.classPathsLack` for `module`. */
	public function lack(module: String): Bool {
		final declared: Array<Array<String>> = [];
		for (oracle in _oracles) {
			final paths: Null<Array<String>> = declaredPaths(oracle);
			if (paths == null || paths.exists(holds.bind(_, module))) return false;
			declared.push(paths);
		}
		return declared.length > 0 && (!_compiles || readNowhere(module, declared));
	}

	/** Whether no build read `module`, or any file outside its `declared` class paths. */
	private function readNowhere(module: String, declared: Array<Array<String>>): Bool {
		final read: Array<CompiledSet> = OracleCoverage.probedOnce(_read, _oracles);
		return ![ for (i => paths in declared) read[i].readsNo(module, paths) ].contains(false);
	}

	/** The directories `oracle` declares it searches: `OracleCache.classRoots` and the compile directory; null when untold. */
	private static function declaredPaths(oracle: OracleConfig): Null<Array<String>> {
		return OracleCache.classRoots(oracle.hxml, oracle.dir)?.concat([OracleCache.compileDir(oracle)]);
	}

	/** Whether the class path `root` has a file of `module`: `Name.hx`, or a target's own `Name.js.hx`. */
	private static function holds(root: String, module: String): Bool {
		#if (sys || nodejs)
		final path: Array<String> = module.split('.');
		final name: String = path.pop() ?? '';
		final dir: String = Path.join([root].concat(path));
		return FileSystem.exists(dir) && FileSystem.readDirectory(dir).exists(entry -> entry.startsWith('$name.') && entry.endsWith('.hx'));
		#else
		return true;
		#end
	}

}
