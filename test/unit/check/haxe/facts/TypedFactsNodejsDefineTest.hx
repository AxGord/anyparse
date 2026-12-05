package unit.check.haxe.facts;

/**
 * A build that defines `nodejs` still gets compiler facts: the hook's own modules compile in the macro
 * context, where the js package is not reachable even though the build says nodejs.
 */
@:nullSafety(Strict) class TypedFactsNodejsDefineTest extends Test {

	@:pin('control')
	@:killer('M-FILE-IDENTITY-NODE-GUARD-LOSES-MACRO')
	public function testABuildDefiningNodejsStillCompilesTheFactsHook(): Void {
		final dir: String = CliFixture.writeTree('typed_facts', [
			{ name: 'Main.hx', source: 'class Main { static function main() { trace(1); } }\n' },
			{ name: 'build.hxml', source: '-cp .\n-main Main\n--js out.js\n-D nodejs\n' }
		]);
		final oracles: Array<OracleConfig> = [{ hxml: 'build.hxml', dir: dir, defines: [] }];
		final facts: Null<CompilerFacts> = TypedFactsProbe.probeAll(oracles);
		Assert.notNull(facts);
		Assert.equals(1, facts?.configurations.length);
		CliFixture.removeDir(dir);
	}

}
