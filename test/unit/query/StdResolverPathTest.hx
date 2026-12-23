package unit.query;

import anyparse.query.Cli;
import anyparse.query.StdResolver;
import sys.FileSystem;
import unit.cli.CliFixture;

/**
 * `StdResolver.stdDir` over a real PATH: the `haxe` it names is found by the resolver itself, with no program of the
 * machine asked where it is.
 */
class StdResolverPathTest extends Test {

	/** Every variable the discovery reads, put back as it was after each test. */
	private static final VARIABLES: Array<String> = ['HAXE_STD_PATH', 'HAXEPATH', 'PATH', 'APQ_NO_STD'];

	/** How the line about a missing std starts. */
	private static final MISSING: String = 'no Haxe std found';

	private static final SOURCE: String = 'class A {\n\n\tpublic function new() {}\n\n}\n';

	/** The toplevel module that marks a directory as a std. */
	private static final STD: String = 'class Std {}';

	/**
	 * A machine with `haxe` on PATH and no `which` there — Windows ships none — still answers the std beside that `haxe`,
	 * ahead of every known install location.
	 */
	@:pin('control')
	@:killer('M-STD-PATH-UNREAD')
	public function testTheStdBesideHaxeOnPathNeedsNoWhich(): Void {
		#if (sys || nodejs)
		final install: String = CliFixture.writeTree('pathstd', [
			{ name: 'haxe', source: '' },
			{ name: 'haxe.exe', source: '' },
			{ name: 'std/Std.hx', source: 'class Std {}' }
		]);
		runnable(install);
		final found: Null<String> = stdDirWith(['PATH' => install]);
		CliFixture.removeDir(install);
		Assert.equals(haxe.io.Path.normalize('$install/std'), found);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * `HAXEPATH`, which the official Windows installer sets to the
	 * compiler's directory, answers ahead of PATH and behind `HAXE_STD_PATH`.
	 */
	@:pin('control')
	@:killer('M-STD-HAXEPATH-UNREAD')
	public function testHaxePathAnswersBetweenTheStdPathAndPath(): Void {
		#if (sys || nodejs)
		final root: String = CliFixture.writeTree('haxepathstd', [
			{ name: 'env/Std.hx', source: 'class Std {}' },
			{ name: 'install/std/Std.hx', source: 'class Std {}' },
			{ name: 'path/haxe', source: '' },
			{ name: 'path/haxe.exe', source: '' },
			{ name: 'path/std/Std.hx', source: 'class Std {}' }
		]);
		runnable('$root/path');
		final installed: Null<String> = stdDirWith(['HAXEPATH' => '$root/install', 'PATH' => '$root/path']);
		final named: Null<String> = stdDirWith([
			'HAXE_STD_PATH' => '$root/env',
			'HAXEPATH' => '$root/install',
			'PATH' => '$root/path'
		]);
		CliFixture.removeDir(root);
		Assert.equals(haxe.io.Path.normalize('$root/install/std'), installed);
		Assert.equals(haxe.io.Path.normalize('$root/env'), named);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The files a Windows PATH names carry an ending and backslashes: an npm-style `haxe.cmd` shim yields to the `haxe.exe` behind it. */
	@:pin('control')
	@:killer('M-STD-FIRST-HAXE-ONLY')
	public function testAWindowsShimYieldsToTheHaxeExeBehindIt(): Void {
		Assert.equals(
			'C:/HaxeToolkit/haxe/std',
			StdResolver.firstSiblingStd(
				['C:\\npm\\haxe.cmd', 'C:\\HaxeToolkit\\haxe\\haxe.exe'], bin -> bin, path -> path == 'C:/HaxeToolkit/haxe/std'
			)
		);
	}

	/**
	 * Only a FILE is the compiler: a PATH entry holding a `haxe` directory (an install's `lib`) or no `haxe` at all is passed over,
	 * whatever `std` lies beside it, and the next entry answers.
	 */
	@:pin('control')
	@:killer('M-RUN-DIRECTORY-AS-PROGRAM')
	public function testAPathEntryWithNoHaxeFileIsPassedOver(): Void {
		#if (sys || nodejs)
		final root: String = CliFixture.writeTree('entrystd', [
			{ name: 'lib/haxe/note.txt', source: '' },
			{ name: 'lib/haxe.exe/note.txt', source: '' },
			{ name: 'lib/std/Std.hx', source: STD },
			{ name: 'bare/std/Std.hx', source: STD },
			{ name: 'install/haxe', source: '' },
			{ name: 'install/haxe.exe', source: '' },
			{ name: 'install/std/Std.hx', source: STD }
		]);
		runnable('$root/install');
		final separator: String = Sys.systemName() == 'Windows' ? ';' : ':';
		final found: Null<String> = stdDirWith(['PATH' => ['$root/lib', '$root/bare', '$root/install'].join(separator)]);
		CliFixture.removeDir(root);
		Assert.equals(haxe.io.Path.normalize('$root/install/std'), found);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A `haxe` no shell may run is no compiler, whatever `std` lies beside it: the runnable one behind it answers. */
	@:pin('control')
	@:killer('M-PROGRAM-PATH-MODE-UNREAD')
	public function testAHaxeWithNoExecuteBitIsPassedOver(): Void {
		#if nodejs
		if (Sys.systemName() == 'Windows') {
			Assert.pass('Windows keeps no execute bit');
			return;
		}
		final root: String = CliFixture.writeTree('modestd', [
			{ name: 'plain/haxe', source: '' },
			{ name: 'plain/std/Std.hx', source: STD },
			{ name: 'install/haxe', source: '' },
			{ name: 'install/std/Std.hx', source: STD }
		]);
		js.node.Fs.chmodSync('$root/plain/haxe', '644');
		runnable('$root/install');
		final found: Null<String> = stdDirWith(['PATH' => '$root/plain:$root/install']);
		CliFixture.removeDir(root);
		Assert.equals(haxe.io.Path.normalize('$root/install/std'), found);
		#else
		Assert.pass('the mode is set on nodejs only');
		#end
	}

	/** A write op resolves by the same scope: with no std it says so once on stderr, and its stdout is what it prints with one. */
	@:pin('control')
	@:killer('M-LINT-MISSING-STD-SILENT')
	public function testAWriteOpSaysAMissingStdOnce(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('missingstdop', [
			{ name: 'install/std/Std.hx', source: STD },
			{ name: 'plain/A.hx', source: SOURCE }
		]);
		final args: Array<String> = ['add-import', '$root/plain/A.hx', 'haxe.ds.StringMap'];
		var said: String = '';
		final without: String = CliFixture.captureStdout(() -> said = stderrOf(args, []));
		var silent: String = '';
		final with: String = CliFixture.captureStdout(() -> silent = stderrOf(args, ['HAXEPATH' => '$root/install']));
		CliFixture.removeDir(root);
		Assert.equals(2, said.split(MISSING).length, 'said exactly once, got: $said');
		Assert.equals(-1, silent.indexOf(MISSING), 'nothing to say, got: $silent');
		Assert.stringContains('import haxe.ds.StringMap;', without);
		Assert.equals(with, without);
		#else
		Assert.pass('stderr is captured on nodejs only');
		#end
	}

	/**
	 * A lint run on a machine where no std is found says so once on stderr, naming the variable that fixes it; a machine with
	 * one, a project that declines it and a process that declines it say nothing.
	 */
	@:pin('control')
	@:killer('M-LINT-MISSING-STD-SILENT')
	public function testALintRunSaysAMissingStdOnce(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('missingstd', [
			{ name: 'install/std/Std.hx', source: 'class Std {}' },
			{ name: 'plain/A.hx', source: SOURCE },
			{ name: 'plain/B.hx', source: SOURCE },
			{ name: 'declined/A.hx', source: SOURCE },
			{ name: 'declined/apq.json', source: '{"resolutionStd":false}' }
		]);
		final missing: String = lintStderr('$root/plain', []);
		final found: String = lintStderr('$root/plain', ['HAXEPATH' => '$root/install']);
		final byProject: String = lintStderr('$root/declined', []);
		final byProcess: String = lintStderr('$root/plain', ['APQ_NO_STD' => '1']);
		CliFixture.removeDir(root);
		Assert.equals(2, missing.split(MISSING).length, 'said exactly once, got: $missing');
		Assert.stringContains('set HAXE_STD_PATH', missing);
		for (silent in [found, byProject, byProcess]) Assert.equals(-1, silent.indexOf(MISSING), 'nothing to say, got: $silent');
		#else
		Assert.pass('stderr is captured on nodejs only');
		#end
	}

	/** Only a run over the grammar the std is written in says a missing std: a Mermaid diagram asks nothing of it. */
	@:pin('control')
	@:killer('M-LINT-MISSING-STD-ANY-GRAMMAR')
	public function testAnotherGrammarsRunSaysNothingOfTheStd(): Void {
		#if nodejs
		final root: String = CliFixture.writeTree('missingstdmmd', [{ name: 'd.mmd', source: 'flowchart TD\n  A --> B\n' }]);
		final said: String = lintStderr('$root/d.mmd', [], 'mermaid');
		CliFixture.removeDir(root);
		Assert.equals(-1, said.indexOf(MISSING), 'nothing to say, got: $said');
		#else
		Assert.pass('stderr is captured on nodejs only');
		#end
	}

	#if (sys || nodejs)
	/** `stdDir` discovered with exactly `values` among `VARIABLES` set. */
	private static function stdDirWith(values: Map<String, String>): Null<String> {
		return withVariables(values, StdResolver.stdDir);
	}

	/**
	 * What a lint of `dir` by the grammar `lang` writes to stderr with
	 * exactly `values` among `VARIABLES` set and no known install location.
	 */
	private static inline function lintStderr(dir: String, values: Map<String, String>, lang: String = 'haxe'): String {
		return stderrOf(['lint', '--no-oracle', '--lang', lang, dir], values);
	}

	/** What the command `args` writes to stderr with exactly `values` among `VARIABLES` set and no known install location. */
	private static function stderrOf(args: Array<String>, values: Map<String, String>): String {
		final known: Array<String> = StdResolver.KNOWN_LOCATIONS.splice(0, StdResolver.KNOWN_LOCATIONS.length);
		var said: Null<String> = null;
		CliFixture.always(
			() -> for (location in known) StdResolver.KNOWN_LOCATIONS.push(location),
			() -> said = withVariables(values, () -> CliFixture.captureStderr(() -> Cli.run(args)))
		);
		return said ?? '';
	}

	/** Gives the `haxe` files of `dir` the execute bits a shell asks for. */
	private static function runnable(dir: String): Void {
		#if nodejs
		for (name in ['haxe', 'haxe.exe']) if (FileSystem.exists('$dir/$name')) js.node.Fs.chmodSync('$dir/$name', '755');
		#end
	}

	/**
	 * `body` run with exactly `values` among `VARIABLES` set. The std memo is dropped on both sides, and a variable that was
	 * unset is removed again, since `haxe` fails on an empty `HAXE_STD_PATH`.
	 */
	private static function withVariables(values: Map<String, String>, body: () -> Null<String>): Null<String> {
		final original: Map<String, Null<String>> = [ for (name in VARIABLES) name => Sys.getEnv(name) ];
		var answer: Null<String> = null;
		StdResolver.resetCache();
		CliFixture.always(() -> {
			for (name => value in original) Sys.putEnv(name, value);
			StdResolver.resetCache();
		}, () -> {
			for (name in VARIABLES) Sys.putEnv(name, values[name]);
			answer = body();
		});
		return answer;
	}
	#end

}
