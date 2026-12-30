package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.BuildModules;
import anyparse.query.StdResolver;

/** Which modules the class paths of a project's builds lack (`BuildModules`). */
class BuildModulesTest extends Test {

	/**
	 * A module is absent when no class path of any build holds a file of it: an hxml's own, the standard library or the compile
	 * directory. Nothing is absent for no build, or for one whose class paths cannot be told.
	 */
	@:pin('control')
	@:killer('M-CLASS-PATH-LIBRARY-UNSEEN')
	@:killer('M-BUILD-LIST-DROPPED')
	public function testAModuleNoBuildHoldsIsLacked(): Void {
		#if (sys || nodejs)
		if (StdResolver.stdDir() == null) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = CliFixture.writeTree('buildmodules', [
			{ name: 'src/p/Held.hx', source: 'package p;\n' },
			{ name: 'src/p/Split.js.hx', source: 'package p;\n' },
			{ name: 'src/p/Note.txt', source: 'no module\n' },
			{ name: 'other/p/Second.hx', source: 'package p;\n' },
			{ name: 'Here.hx', source: 'class Here {}\n' },
			{ name: 'first.hxml', source: '-cp src\n' },
			{ name: 'second.hxml', source: '--class-path=other\n' }
		]);
		final builds: Array<OracleConfig> = [build(dir, 'first.hxml'), build(dir, 'second.hxml')];
		final modules: BuildModules = new BuildModules(builds, false);
		for (module in ['p.Free', 'p.Hel', 'p.Note', 'q.Held']) Assert.isTrue(modules.lack(module), module);
		for (module in ['p.Held', 'p.Split', 'p.Second', 'Here', 'haxe.Json']) Assert.isFalse(modules.lack(module), module);
		Assert.isFalse(new BuildModules([], false).lack('p.Free'), 'no build');
		Assert.isFalse(new BuildModules([builds[0], build(dir, 'missing.hxml')], false).lack('p.Free'), 'an unreadable build');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An hxml that moves the directory its class paths start from, or spells one by an environment variable, tells none. */
	@:pin('control')
	@:killer('M-HXML-DIRECTORY-UNMOVED')
	public function testABuildWhoseClassPathsAreNotTheirTextLacksNothing(): Void {
		#if (sys || nodejs)
		if (StdResolver.stdDir() == null) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final hxmls: Array<String> = [
			'--cwd sub\n-cp ../src\n',
			'-C sub\n-cp ../src\n',
			'--cwd=sub\n-cp ../src\n',
			'-cp %SOURCES%\n',
			'inner.hxml\n-cp src\n',
			'--cwd sub\nplain.hxml\n-cp ../src\n'
		];
		final dir: String = CliFixture.writeTree('buildmodules_moved', [
			{ name: 'src/p/Held.hx', source: 'package p;\n' },
			{ name: 'inner.hxml', source: '--cwd sub\n' },
			{ name: 'plain.hxml', source: '-main Main\n' }
		].concat([ for (i => text in hxmls) { name: '$i.hxml', source: text } ]));
		for (i => text in hxmls) Assert.isFalse(new BuildModules([build(dir, '$i.hxml')], false).lack('p.Free'), text);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A class path a macro adds is no text of the hxml: a compiled build shows it by the file of the module it read there, or
	 * by any file outside its declared class paths. One that does not typecheck shows nothing.
	 */
	@:pin('control')
	@:killer('M-BUILD-READS-UNASKED')
	@:killer('M-BUILD-COMPILE-REFUSED')
	public function testAModuleReadFromAClassPathAMacroAddsIsNotLacked(): Void {
		#if (sys || nodejs)
		if (StdResolver.stdDir() == null) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		function main(name: String, value: String): String
			return 'class $name {\n\tstatic function main():Void {\n\t\ttrace($value);\n\t}\n}\n';
		function adding(path: String, name: String): String
			return '-cp src\n--macro haxe.macro.Compiler.addClassPath("$path")\n-main $name\n';
		final tree: String = CliFixture.writeTree('buildmodules_read', [
			{ name: 'proj/src/Plain.hx', source: main('Plain', '1') },
			{ name: 'proj/src/Inner.hx', source: main('Inner', 'p.Hidden') },
			{ name: 'proj/src/Outer.hx', source: main('Outer', 'q.Far') },
			{ name: 'proj/src/Broken.hx', source: main('Broken', 'absent') },
			{ name: 'proj/hid/p/Hidden.hx', source: 'package p;\n\nclass Hidden {}\n' },
			{ name: 'out/q/Far.hx', source: 'package q;\n\nclass Far {}\n' },
			{ name: 'proj/Plain.hxml', source: '-cp src\n-main Plain\n' },
			{ name: 'proj/Inner.hxml', source: adding('hid', 'Inner') },
			{ name: 'proj/Outer.hxml', source: adding('../out', 'Outer') },
			{ name: 'proj/Broken.hxml', source: '-cp src\n-main Broken\n' }
		]);
		final builds: Map<String, OracleConfig> = [
			for (name in ['Plain', 'Inner', 'Outer', 'Broken']) name => build('$tree/proj', '$name.hxml')
		];
		for (name => oracle in builds)
			Assert.equals(name == 'Plain' || name == 'Inner', new BuildModules([oracle], true).lack('p.Free'), '$name: p.Free');
		Assert.isFalse(new BuildModules([ for (oracle in builds) oracle ], true).lack('p.Free'), 'one build of several is enough');
		for (name in ['Plain', 'Inner']) {
			final oracle: Null<OracleConfig> = builds[name];
			if (oracle != null) Assert.equals(name == 'Plain', new BuildModules([oracle], true).lack('p.Hidden'), '$name: p.Hidden');
		}
		for (oracle in builds) Assert.isTrue(new BuildModules([oracle], false).lack('p.Hidden'), 'unseen by a run that compiles nothing');
		CliFixture.removeDir(tree);
		#else
		Assert.pass('non-sys target');
		#end
	}

	private static function build(dir: String, hxml: String): OracleConfig {
		return { hxml: hxml, dir: dir, defines: [] };
	}

}
