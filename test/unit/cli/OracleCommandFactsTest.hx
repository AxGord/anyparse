package unit.cli;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.haxe.facts.TypedFactsCache;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.Cli;
import anyparse.query.ExitCode;
import testkit.TestConfigs;
import unit.check.CompileCounter;

/**
 * `apq oracle --facts`: one compile of a configuration leaves its verdict and its typed facts, so the lint after it compiles
 * nothing. Compiles are counted by the fixture's own build (`CompileCounter`).
 */
@:nullSafety(Strict) final class OracleCommandFactsTest extends Test {

	#if nodejs
	/** The rule the fixture's nested switch makes ask for the compiler's facts. */
	private static final ASKS_FACTS: Array<String> = ['--rule', 'collapse-nested-switch'];

	private static final HXML: String = '-cp .\n-main Good\n--macro Refuse.run()\n${CompileCounter.MACRO}';

	/** Refuses the build unless `table.txt` says `ok`, which no fingerprint of the sources sees. */
	private static final REFUSE: String = 'class Refuse {\n\tstatic function run() {\n\t\tif (sys.io.File.getContent("table.txt") != "ok") '
		+ 'haxe.macro.Context.fatalError("refused table", haxe.macro.Context.currentPos());\n\t}\n}\n';
	#end

	/** The lint after the run asks the facts and the verdict, and finds both stored. */
	@:pin('control')
	@:killer('M-ORACLE-FACTS-FLAG-IGNORED')
	public function testALintAfterAFactsRunCompilesNothing(): Void {
		#if nodejs
		project((dir, file) -> {
			confirmed(['--facts', file]);
			Assert.equals(1, CompileCounter.count(dir), 'one compile answered the verdict and wrote the facts');
			Assert.stringContains('compiler oracle verdict reused', linted(file));
			Assert.equals(1, CompileCounter.count(dir), 'the lint compiled nothing');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/** Facts stored for this input answer the verdict too, while a run without the flag always compiles. */
	@:pin('control')
	@:killer('M-ORACLE-FACTS-ASKED-WITHOUT-MEMO')
	public function testOnlyAFactsRunReusesWhatIsStored(): Void {
		#if nodejs
		project((dir, file) -> {
			confirmed(['--facts', file]);
			confirmed(['--facts', file]);
			Assert.equals(1, CompileCounter.count(dir), 'the stored facts carry the verdict of the compile that wrote them');
			confirmed([file]);
			Assert.equals(2, CompileCounter.count(dir), 'the plain command compiles whatever is stored');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/**
	 * A configuration whose facts compile fails is rejected with the compiler's own errors, though an earlier run left a green
	 * typecheck of the same sources that the run's memo would recall.
	 */
	@:pin('control')
	@:killer('M-ORACLE-FACTS-RED-FROM-THE-MEMO')
	public function testAFailedFactsCompileIsTypecheckedPlainly(): Void {
		#if nodejs
		project((dir, file) -> {
			confirmed(['--facts', file]);
			for (config in TestConfigs.oracles(TestConfigs.discover(file), new HaxeQueryPlugin())) TypedFactsCache.forget(config);
			File.saveContent('$dir/table.txt', 'bad');
			final err: String = said(['--facts', file], ExitCode.EXIT_RUNTIME);
			Assert.stringContains('no compiler facts — the compile failed', err);
			Assert.isTrue(~/does NOT typecheck:\n[^\n]*refused table/.match(err), err);
			Assert.stringContains('0 of 1 configuration(s) typecheck, 1 do NOT', err);
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/** A project that names no build has nothing to typecheck, and the command says that instead of counting no verdicts. */
	@:pin('control')
	@:killer('M-ORACLE-NO-BUILD-COUNTS-NOTHING')
	public function testAProjectThatNamesNoBuildHasNothingToTypecheck(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('oraclenobuild', [
			{ name: 'Good.hx', source: 'class Good {}\n' },
			{ name: 'apq.json', source: '{"rules":{}}' }
		]);
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			final err: String = said(['--facts', '$dir/Good.hx'], ExitCode.EXIT_OK);
			Assert.stringContains('no compilerOracle configured for $dir/Good.hx — nothing to typecheck', err);
			Assert.isTrue(err.indexOf('configuration(s) typecheck') < 0, err);
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/**
	 * Each configuration of a project that typechecks in part gets its own verdict: the rejected one, which is compiled plainly
	 * apart from the others, is the one named, and only it is compiled by the next run.
	 */
	@:pin('control')
	@:killer('M-ORACLE-FACTS-VERDICTS-OUT-OF-ORDER')
	public function testEachConfigurationOfAMixedProjectGetsItsOwnVerdict(): Void {
		#if nodejs
		final builds: Array<{ name: String, source: String }> = [
			for (name in ['first', 'middle', 'last'])
				{ name: '$name.hxml', source: '-cp .\n-main ${name == 'middle' ? 'Bad' : 'Good'}\n${CompileCounter.macroOf(name)}' }
		];
		final counted: String = '2 of 3 configuration(s) typecheck, 1 do NOT';
		projectOf(builds, (dir, file) -> {
			final err: String = said(['--facts', file], ExitCode.EXIT_RUNTIME);
			Assert.stringContains('/first.hxml typechecks', err);
			Assert.isTrue(~/\/middle\.hxml does NOT typecheck:\n[^\n]*Bad\.hx[^\n]*String should be Int/.match(err), err);
			Assert.stringContains('/last.hxml typechecks', err);
			Assert.stringContains(counted, err);
			final rejected: Int = CompileCounter.count(dir, 'middle');
			Assert.stringContains(counted, said(['--facts', file], ExitCode.EXIT_RUNTIME));
			Assert.equals(1, CompileCounter.count(dir, 'first'), 'the first one is answered from the store');
			Assert.equals(1, CompileCounter.count(dir, 'last'), 'and so is the last');
			Assert.isTrue(CompileCounter.count(dir, 'middle') > rejected, 'the rejected one is compiled again');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/** Under `APQ_NO_ORACLE_CACHE` the facts are compiled and not stored, so the next run finds none. */
	@:pin('control')
	@:killer('M-RUNMEMO-REPORT-IGNORES-THE-SWITCH')
	public function testAFactsRunUnderTheCacheSwitchStoresNothing(): Void {
		#if nodejs
		project((dir, file) -> {
			CliFixture.withEnv('APQ_NO_ORACLE_CACHE', '1', () -> confirmed(['--facts', file]));
			Assert.equals(1, CompileCounter.count(dir), 'one compile answered the verdict');
			confirmed(['--facts', file]);
			Assert.equals(2, CompileCounter.count(dir), 'the run without the switch found no stored facts');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/**
	 * A build of several arms leaves no facts behind, so the next run and the lint compile it again, as the help page says. Two
	 * readings refuse such a transcript, each on its own, so no one cut stores it.
	 */
	@:pin('guard')
	public function testABuildOfSeveralArmsIsCompiledByEveryRun(): Void {
		#if nodejs
		final arms: Array<String> = [ for (name in ['one', 'two']) '-cp .\n-main Good\n${CompileCounter.macroOf(name)}' ];
		projectOf([{ name: 'arms.hxml', source: arms.join('--next\n') }], (dir, file) -> {
			confirmed(['--facts', file]);
			final first: Int = CompileCounter.count(dir, 'two');
			confirmed(['--facts', file]);
			final second: Int = CompileCounter.count(dir, 'two');
			Assert.isTrue(second > first, 'the next run compiles it again');
			Assert.stringContains('compiler oracle verdict reused', linted(file));
			Assert.isTrue(CompileCounter.count(dir, 'two') > second, 'and so does the lint');
		});
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/**
	 * Run `body` on the directory and the source of a fresh project that declares `builds` in this order, or pass when no
	 * compiler is available. The first build must typecheck.
	 */
	private static function projectOf(builds: Array<{ name: String, source: String }>, body: (dir: String, file: String) -> Void): Void {
		final salt: Int = Std.random(0x7fffffff);
		final declared: String = builds.map(build -> '{"hxml":"${build.name}"}').join(',');
		final dir: String = CliFixture.writeTree('oraclefacts', builds.concat([
			{
				name: 'Good.hx',
				source: 'class Good {\n\tstatic function main() {\n\t\tfinal xs = [$salt, 2];\n\t\tswitch xs.length {\n\t\t\tcase 2:\n'
				+ '\t\t\t\tswitch xs[1] {\n\t\t\t\t\tcase 1: trace(1);\n\t\t\t\t\tcase _:\n\t\t\t\t}\n\t\t\tcase _:\n\t\t}\n\t}\n}\n'
			},
			{ name: 'Bad.hx', source: 'class Bad {\n\tstatic function main() {\n\t\tfinal n: Int = "text";\n\t}\n}\n' },
			{ name: 'Refuse.hx', source: REFUSE },
			{ name: 'Counter.hx', source: CompileCounter.SOURCE },
			{ name: 'apq.json', source: '{"compilerOracle":[$declared]}' },
			{ name: 'table.txt', source: 'ok' }
		]));
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			if (!CompilerOracle.typecheck(builds[0].name, dir).match(Confirmed)) {
				Assert.pass('haxe unavailable — skipped');
				return;
			}
			sys.FileSystem.deleteFile('$dir/compiles.log');
			body(dir, '$dir/Good.hx');
		});
	}

	/** What a lint of `file` that asks the compiler's facts says on stderr. */
	private static function linted(file: String): String {
		return CliFixture.captureStderr(() -> CliFixture.captureStdout(() -> Cli.run(['lint', file].concat(ASKS_FACTS))));
	}

	#if nodejs
	/** `projectOf` a project of one build, which refuses a `table.txt` that does not say `ok`. */
	private static function project(body: (dir: String, file: String) -> Void): Void {
		projectOf([{ name: 'check.hxml', source: HXML }], body);
	}

	/** What `apq oracle` with `args` says on stderr, its exit status held to `exit`. */
	private static function said(args: Array<String>, exit: Int): String {
		var status: Int = -1;
		final err: String = CliFixture.captureStderr(() -> status = Cli.run(['oracle'].concat(args)));
		Assert.equals(exit, status, err);
		return err;
	}

	/** `apq oracle` with `args` confirms the project's one configuration. */
	private static function confirmed(args: Array<String>): Void {
		Assert.stringContains('1 of 1 configuration(s) typecheck, 0 do NOT', said(args, ExitCode.EXIT_OK));
	}
	#end

}
