package unit.check.haxe.oracle;

import anyparse.core.TempScratch;
import anyparse.query.CachingGrammarPlugin.LibrarySources;
import anyparse.query.CachingGrammarPlugin.ResolutionScope;
import anyparse.query.Cli;
import anyparse.query.CompilerFacts;
import anyparse.query.OracleProvider.AheadBuilds;
import anyparse.query.OracleProvider.StartedProbe;
import anyparse.query.RunLedger;
import anyparse.query.cli.command.LintArgs;
import anyparse.query.cli.command.LintOracleRun;
import haxe.Exception;

/**
 * How a lint run wires its compiles: the configurations it prepares remember what the compiler answered
 * (`OracleRunMemo`), and a run given every rule starts its facts compiles before its first pass and ends them when no
 * check asked.
 *
 * Compiles are counted by the compiler itself: the fixture's hxml runs an init macro (`Counter.hit`) that appends a
 * line to `compiles.log` in the project directory.
 */
@:nullSafety(Strict)
final class OracleRunWiringTest extends Test {

	#if (sys || nodejs)
	private static final GOOD: String = 'class Good {\n\tpublic function new() {}\n\n\tstatic function main() {\n\t\tfinal a:Good = new '
		+ 'Good();\n\t\tvar x:Dynamic = a;\n\t\tvar y:Good = x;\n\t\ttrace(y);\n\t}\n}\n';
	private static final HXML: String = '-cp .\n-main Good\n${CompileCounter.MACRO}';
	private static final APQLINT: String = '{"compilerOracle":"check.hxml","rules":{"avoid-dynamic":{"enabled":true}}}';
	private static final LIB_A: String = 'package lib;\n\nclass A {\n\tpublic var x:Int = 1;\n\n\tpublic function new() {}\n}\n';
	#end

	/**
	 * A `--fix` run compiles each tree it asks about once: the risky phase's baseline (with `-v`) also answers its
	 * coverage probe, and the verification of the applied edit also answers the next phase's baseline of that tree.
	 */
	@:pin('control')
	@:killer('M-RUNMEMO-NOT-ATTACHED')
	public function testALintRunCompilesEachTreeOnce(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = project();
		if (dir == null) return;
		// a warm server compiles the first tree again, which this case does not count
		final servers: Null<String> = Sys.getEnv('APQ_NO_ORACLE_SERVER');
		Sys.putEnv('APQ_NO_ORACLE_SERVER', '1');
		Cli.run(['lint', '$dir/Good.hx', '--fix', '--rule', 'avoid-dynamic']);
		Sys.putEnv('APQ_NO_ORACLE_SERVER', servers ?? '0');
		Assert.isTrue(sys.io.File.getContent('$dir/Good.hx').indexOf('var x:Good') >= 0, 'the risky edit was verified and applied');
		Assert.equals(2, CompileCounter.count(dir), 'the baseline of the first tree and the verification of the second, nothing else');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A project whose own sources reach the compile through `-lib` (a local `.haxelib` whose dev path is the project's
	 * `src`): the compiler's classpath directories are hashed once per process, so without the run's own hash of what it
	 * writes, the edited file fingerprinted at its old content and the verification was answered from the baseline.
	 */
	@:pin('control')
	@:killer('M-RUNMEMO-WRITTEN-UNHASHED')
	public function testAnEditReachedThroughALibraryIsCompiled(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('runwiringlib', [
			{ name: 'src/Main.hx', source: 'class Main {\n\tstatic function main() {\n\t\tlib.B.poke(new lib.A());\n\t}\n}\n' },
			{ name: 'src/lib/A.hx', source: LIB_A },
			{
				name: 'src/lib/B.hx',
				source: 'package lib;\n\nclass B {\n\tpublic static function poke(a:A):Void {\n\t\ta.x = 2;\n\t}\n}\n'
			},
			{ name: 'build.hxml', source: '-lib mylib\n-main Main\n-js out.js\n' },
			{ name: 'apq.json', source: '{"compilerOracle":"build.hxml"}' },
			{ name: '.haxelib/.repo-version', source: '1\n' },
			{ name: '.haxelib/mylib/.dev', source: '' }
		]);
		sys.io.File.saveContent('$dir/.haxelib/mylib/.dev', '$dir/src/');
		if (Cli.run(['oracle', '$dir/src/lib/A.hx']) != 0) {
			CliFixture.removeDir(dir);
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		Cli.run(['lint', '$dir/src/lib/A.hx', '--fix', '--rule', 'prefer-final-public-field']);
		Assert.equals(LIB_A, sys.io.File.getContent('$dir/src/lib/A.hx'), 'B writes the field, so the compiler refuses the final');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Only a `--fix` run that could be asked for the facts and is given every rule starts their compiles ahead.
	 */
	@:pin('control')
	@:killer('M-FACTS-NEVER-EARLY')
	public function testAFixRunGivenEveryRuleStartsTheFactsEarly(): Void {
		Assert.isTrue(LintOracleRun.startsFactsEarly(true, 1, false, false, true));
	}

	/**
	 * A `--fix` run whose facts compiles do not start early (a `--rule` subset) starts the run's warm servers at once;
	 * one that starts them early does so when they are in, and a report or an oracle-less run starts none.
	 */
	@:pin('control')
	@:killer('M-SERVERS-NEVER-AT-ONCE')
	public function testAFixRunWithoutEarlyFactsStartsItsServersAtOnce(): Void {
		Assert.isTrue(LintOracleRun.startsServersAtOnce(false, 1, false, true), 'a --rule fix run');
		Assert.isFalse(LintOracleRun.startsServersAtOnce(true, 1, false, true), 'a run that starts them behind its early facts');
		Assert.isFalse(LintOracleRun.startsServersAtOnce(false, 1, false, false), 'a report');
		Assert.isFalse(LintOracleRun.startsServersAtOnce(false, 1, true, true), 'a --no-oracle run');
		Assert.isFalse(LintOracleRun.startsServersAtOnce(false, 0, false, true), 'no configuration');
	}

	/** M-FACTS-NEVER-EARLY answers false everywhere, which is what this case expects, so it stays green. */
	@:pin('guard') // noqa: guard-pin-arm-reach
	public function testAReportANarrowedOrAnOracleLessRunAsksOnDemand(): Void {
		Assert.isFalse(LintOracleRun.startsFactsEarly(true, 1, false, false, false), 'a report, whose checks never ask');
		Assert.isFalse(LintOracleRun.startsFactsEarly(true, 1, false, true, true), 'a --rule run');
		Assert.isFalse(LintOracleRun.startsFactsEarly(true, 1, true, false, true), 'a --no-oracle run');
		Assert.isFalse(LintOracleRun.startsFactsEarly(true, 0, false, false, true), 'no configuration');
		Assert.isFalse(LintOracleRun.startsFactsEarly(false, 1, false, false, true), 'no resolution scope');
	}

	/**
	 * Only a run given every rule reads its builds off the facts compiles, which carry their probe: a run narrowed by
	 * `--rule` or `--category` may ask the builds and never the facts, so its builds take the define probe alone.
	 */
	@:pin('control')
	@:killer('M-FACTS-CARRY-CATEGORY')
	public function testOnlyARunGivenEveryRuleReadsTheBuildsOffTheFacts(): Void {
		final oracles: Array<OracleConfig> = [{ hxml: 'check.hxml', dir: '.', defines: [] }];
		final resolution: ResolutionScope = {
			declared: true,
			sources: () -> { report: [], projectRoots: [], library: new LibrarySources([]) }
		};
		function carried(args: Array<String>): Bool {
			final ahead: AheadBuilds = { probe: null };
			final scope: Null<ResolutionScope> = LintOracleRun.withCompilerFacts(
				new HaxeQueryPlugin(), resolution, oracles, null, null, null, ahead,
				LintArgs.parseLintArgs(args.concat(['Main.hx']), new RunLedger())
			);
			return scope?.facts != null && ahead.facts != null;
		}
		Assert.isTrue(carried([]), 'a run given every rule');
		Assert.isFalse(carried(['--category', 'types']), 'a --category run');
		Assert.isFalse(carried(['--rule', 'avoid-dynamic']), 'a --rule run');
	}

	/**
	 * The facts compiles a run started and no check asked for are ended with the run, their probe directories deleted. A
	 * `--fix` run that completes asks for them before its first write (`CachingGrammarPlugin.compilerFactsSettled`), which
	 * deletes them; one a failure ends first never asks, and `endingCompiles` ends them on that way out too.
	 */
	@:pin('control')
	@:killer('M-FACTS-EARLY-DIRS-LEFT')
	public function testUnaskedEarlyFactsLeaveNothingBehind(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = project();
		if (dir == null) return;
		final before: Array<String> = factsDirs();
		Cli.run(['lint', '$dir/Good.hx', '--fix']);
		Assert.same(before, factsDirs(), 'no probe directory outlives the run');
		final oracles: Array<OracleConfig> = [{ hxml: 'check.hxml', dir: dir, defines: [] }];
		final early: StartedProbe<CompilerFacts> = new HaxeQueryPlugin().startFacts(oracles);
		Assert.equals(before.length + 1, factsDirs().length, 'the early compile was given its probe directory');
		Assert.raises(() ->
			LintOracleRun.endingCompiles(
				new HaxeQueryPlugin(), early, { probe: null }, oracles, () -> throw new Exception('a check failed')
			)
		);
		Assert.same(before, factsDirs(), 'no probe directory outlives a run a failure ended');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A `--category` run goes through the command as a `--rule` run does: the edit its rules make is verified by the compiler,
	 * and no facts probe directory outlives the run.
	 */
	@:pin('guard')
	public function testACategoryFixRunIsVerifiedByTheCompilerAndLeavesNoFactsCompileBehind(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = project();
		if (dir == null) return;
		final before: Array<String> = factsDirs();
		Cli.run(['lint', '$dir/Good.hx', '--fix', '--category', 'types']);
		Assert.isTrue(sys.io.File.getContent('$dir/Good.hx').indexOf('var x:Good') >= 0, 'the category run applied the verified edit');
		Assert.isTrue(CompileCounter.count(dir) > 0, 'the compiler verified it through the command');
		Assert.same(before, factsDirs(), 'no facts probe directory outlives a category fix run');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** The fixture project, or null (the test passed) when no compiler is available. */
	private static function project(): Null<String> {
		final dir: String = CliFixture.writeDir('runwiring', [
			{ name: 'Good.hx', source: GOOD },
			{ name: 'Counter.hx', source: CompileCounter.SOURCE },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: APQLINT }
		]);
		final probe: Int = Cli.run(['oracle', '$dir/Good.hx']);
		if (sys.FileSystem.exists('$dir/compiles.log')) sys.FileSystem.deleteFile('$dir/compiles.log');
		if (probe == 0) return dir;
		CliFixture.removeDir(dir);
		Assert.pass('haxe unavailable — skipped');
		return null;
	}


	/** The facts compiles' probe directories under the scratch root, sorted. */
	private static function factsDirs(): Array<String> {
		final found: Array<String> = [
			for (entry in sys.FileSystem.readDirectory(TempScratch.root()))
				if (StringTools.startsWith(entry, 'anyparse-typed-facts-')) entry
		];
		found.sort(anyparse.util.Compare.compareString);
		return found;
	}
	#end

}
