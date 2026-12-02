package unit.check.haxe.oracle;

import anyparse.query.Cli;

/**
 * A `--fix` run narrowed by `--rule` starts the run's warm servers like one given every rule: a server's first compile
 * runs the fixture's counting macro too, so a run with servers compiles more than the cold baseline and verification
 * alone.
 */
@:nullSafety(Strict)
final class OracleRunRuleSubsetServersTest extends Test {

	#if (sys || nodejs)
	private static final GOOD: String = 'class Good {\n\tpublic function new() {}\n\n\tstatic function main() {\n\t\tfinal a:Good = new '
		+ 'Good();\n\t\tvar x:Dynamic = a;\n\t\tvar y:Good = x;\n\t\ttrace(y);\n\t}\n}\n';
	#end

	@:pin('control')
	@:killer('M-SERVERS-NEVER-AT-ONCE')
	public function testARuleSubsetFixRunStartsTheRunsServers(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('rulesubsetservers', [
			{ name: 'Good.hx', source: GOOD },
			{ name: 'Counter.hx', source: CompileCounter.SOURCE },
			{ name: 'check.hxml', source: '-cp .\n-main Good\n${CompileCounter.MACRO}' },
			{ name: 'apq.json', source: '{"compilerOracle":"check.hxml","rules":{"avoid-dynamic":{"enabled":true}}}' }
		]);
		final probe: Int = Cli.run(['oracle', '$dir/Good.hx']);
		if (sys.FileSystem.exists('$dir/compiles.log')) sys.FileSystem.deleteFile('$dir/compiles.log');
		if (probe != 0) {
			CliFixture.removeDir(dir);
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final ran: Int = Cli.run(['lint', '$dir/Good.hx', '--fix', '--rule', 'avoid-dynamic']);
		Assert.equals(0, ran, 'the run fixed what it found');
		Assert.isTrue(sys.io.File.getContent('$dir/Good.hx').indexOf('var x:Good') >= 0, 'the risky edit was verified and applied');
		Assert.isTrue(CompileCounter.count(dir) > 2, 'a server compiled the tree besides the cold baseline and the verification');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

}
