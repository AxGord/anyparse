package unit.check.config;

import anyparse.check.LintConfig;
import anyparse.check.config.GenerateSteps;
import testkit.TestConfigs;

using Lambda;
using StringTools;

/**
 * The declarative `generate` object of a `compilerOracle` entry (`GenerateStepsReader`, through
 * `OracleDeclarationReader`): read into `GenerateSteps` whose compact JSON is the generation's identity, and an
 * object that cannot be a set of steps drops its whole entry with a line, never keeping the entry without its generation.
 */
@:nullSafety(Strict) final class GenerateStepsReaderTest extends Test {

	@:pin('control')
	@:killer('M-STEPS-OBJECT-IGNORED')
	public function testTheObjectFormIsReadIntoSteps(): Void {
		final config: LintConfig = LintConfig.parse(
			'{"compilerOracle":[{"hxml":"dist/a/a.hxml","generate":{"clean":["dist/a"],"run":["haxelib","run","lime","update","mac"],'
			+ '"keep":["haxe"],"write":[{"path":"dist/a/o.hxml","lines":["a.hxml"]}],"hosts":["mac"],'
			+ '"needs":[{"what":"lime setup","run":["haxelib","run","lime","config","X"]}]}}]}',
			'/tmp/proj'
		);
		final oracles: Array<OracleConfig> = TestConfigs.oracles(config, new HaxeQueryPlugin());
		Assert.equals(1, oracles.length, 'the entry is kept: ${config.drops()}');
		final steps: Null<GenerateSteps> = oracles[0].generate?.steps;
		Assert.notNull(steps, 'the object is read as steps');
		if (steps == null) return;
		Assert.same(['haxelib', 'run', 'lime', 'update', 'mac'], steps.run);
		Assert.same(['dist/a'], steps.clean, 'paths stay as declared, against the config directory');
		Assert.same(['haxe'], steps.keep);
		Assert.same(['mac'], steps.hosts);
		Assert.equals('dist/a/o.hxml', steps.write[0].path);
		Assert.equals('lime setup', steps.needs[0].what);
		final command: String = oracles[0].generate?.command ?? '';
		Assert.isTrue(command.contains('"run":["haxelib","run","lime","update","mac"]'), 'the identity is the compact JSON: $command');
		Assert.equals('/tmp/proj', oracles[0].generate?.root, 'the steps run from the config directory');
		Assert.equals(0, config.drops().length, 'nothing dropped: ${config.drops()}');
		Assert.equals(true, oracles[0].generate?.probeDir, 'no dir: the compile directory is probed once the hxml exists');
		final minimal: LintConfig = LintConfig.parse(
			'{"compilerOracle":[{"hxml":"a.hxml","dir":"d","generate":{"run":["x"]}}]}', '/tmp/proj'
		);
		final kept: Array<OracleConfig> = TestConfigs.oracles(minimal, new HaxeQueryPlugin());
		Assert.same(['x'], kept[0]?.generate?.steps?.run, 'a run alone is a set of steps: ${minimal.drops()}');
		Assert.equals(false, kept[0]?.generate?.probeDir, 'a declared dir is never probed');
		final detached: LintConfig = LintConfig.parse('{"compilerOracle":[{"hxml":"/tmp/a.hxml","generate":{"run":["x"]}}]}');
		Assert.equals(
			false, TestConfigs.oracles(detached, new HaxeQueryPlugin())[0]?.generate?.probeDir,
			'without a config directory nothing is probed'
		);
		final neither: LintConfig = LintConfig.parse('{"compilerOracle":[{"hxml":"a.hxml","generate":5}]}', '/tmp/proj');
		Assert.isNull(TestConfigs.oracles(neither, new HaxeQueryPlugin())[0]?.generate, 'a generate of no form generates nothing');
		Assert.isTrue(neither.drops().exists(d -> d.contains('neither a command line nor an object of steps')), '${neither.drops()}');
	}

	/** Each way an object can fail to be a set of steps drops its entry, with a line naming that way. */
	@:pin('control')
	@:killer('M-STEPS-BROKEN-ENTRY-KEPT')
	@:killer('M-STEPS-PATH-ESCAPES')
	@:killer('M-STEPS-ANY-HOST-NAME')
	public function testAnObjectThatIsNoSetOfStepsDropsTheEntry(): Void {
		for (wrong in [
			{ generate: '{"run":[]}', says: '"run" is not a non-empty array of strings' },
			{ generate: '{"run":["x",1]}', says: '"run" is not a non-empty array of strings' },
			{ generate: '{"run":"x"}', says: '"run" is not an array' },
			{ generate: '{"clean":["dist"]}', says: 'names no "run"' },
			{ generate: '{"run":["x"],"clean":[1]}', says: '"clean" holds a value that is not a string' },
			{ generate: '{"run":["x"],"clean":["../up"]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"clean":["/abs"]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"clean":[".."]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"clean":["."]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"clean":[""]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"write":[{"path":"..","lines":[]}]}', says: 'does not lie inside' },
			{ generate: '{"run":["x"],"hosts":["amiga"]}', says: '"hosts" names "amiga"' },
			{ generate: '{"run":["x"],"hosts":[1]}', says: '"hosts" holds a value that is not a string' },
			{ generate: '{"run":["x"],"clean":["d"],"keep":["haxe",1]}', says: '"keep" holds a value that is not a string' },
			{ generate: '{"run":["x"],"keep":["haxe"]}', says: '"keep" prunes the "clean" directories' },
			{ generate: '{"run":["x"],"oops":[]}', says: 'declares unknown key "oops"' },
			{ generate: '{"run":["x"],"write":[{"path":"a"}]}', says: 'not a {"path", "lines"} object' },
			{ generate: '{"run":["x"],"write":[{"path":"a","lines":[1]}]}', says: 'not a {"path", "lines"} object' },
			{ generate: '{"run":["x"],"write":[{"path":"a","lines":[],"x":1}]}', says: 'a key other than' },
			{ generate: '{"run":["x"],"needs":[{"what":"w"}]}', says: 'not a {"what", "run"} object' },
			{ generate: '{"run":["x"],"needs":[{"what":"w","run":["c"],"x":1}]}', says: 'a key other than' }
		]) {
			final config: LintConfig = LintConfig.parse('{"compilerOracle":[{"hxml":"a.hxml","generate":${wrong.generate}}]}', '/tmp/proj');
			Assert.equals(0, TestConfigs.oracles(config, new HaxeQueryPlugin()).length, '${wrong.generate} drops its entry');
			final line: String = config.drops().find(d -> d.contains('"generate"') && d.contains('dropped')) ?? '';
			Assert.isTrue(line.contains(wrong.says), '${wrong.generate} says ${wrong.says}: $line');
			Assert.isTrue(wrong.says == 'names no "run"' || !line.contains('names no "run"'), 'a missing run is named only alone: $line');
		}
	}

}
