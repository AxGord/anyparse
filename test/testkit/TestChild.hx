package testkit;

import anyparse.grammar.json.JValueWriter;

using StringTools;

#if nodejs
import anyparse.proc.ProcessRun;
import anyparse.proc.ProcessSpawn;
import anyparse.proc.ProcessRun;
import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.LintConfig.OracleGenerate;
import anyparse.check.haxe.oracle.OracleGeneration;
import anyparse.proc.SpawnJob;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JsonFormat;
#end

/**
 * The test binary run as a CHILD PROCESS by a test that needs a second `apq`-like process — a concurrent run over the
 * same generation locks, or a parent to SIGKILL. `APQ_TEST_CHILD` names the role and the child exits once it is done,
 * so the suite never starts:
 *
 *  - `prepare`: `OracleGeneration.prepare` over the configurations in the JSON file `APQ_TEST_CHILD_INPUT`, writing
 *    each resulting configuration's `unavailable` reason (or null) as JSON to `APQ_TEST_CHILD_OUTPUT`;
 *  - `spawn`: `ProcessSpawn.runAll` over the jobs in the JSON file `APQ_TEST_CHILD_INPUT`, two at a time;
 *  - `bounded-run` / `bounded-pending`: the same jobs through `ProcessSpawn.runAll` / `ProcessSpawn.startAll` + `await`,
 *    the driver bounded by `APQ_TEST_CHILD_BOUND` ms and granted `APQ_TEST_CHILD_SILENCE` ms between two heartbeats (the
 *    batch's default when empty), writing the runs as JSON to `APQ_TEST_CHILD_OUTPUT` - so a test can wedge a driver and
 *    still end, by killing this process, when the bound fails to;
 *  - `flood`: the content of `APQ_TEST_CHILD_INPUT` printed to stdout, then `Sys.exit` — the suite's own way out;
 *  - `lint-warn`: the hook entry `LintWarn.main` over this process's stdin - so a copy of this binary in the `bin/` of a
 *    scratch tree is the installed hook of that tree.
 *
 * It is the CHILD's code that is under test, which is why it is this binary — a mutation arm's cut reaches it.
 */
class TestChild {

	/** Milliseconds `wedge` gives its child before it kills it: far past the bound a test sets, far short of forever. */
	private static inline final WEDGE_DEADLINE: Int = 30000;

	/** Run the child role this process was started for; false when it was started as the suite. */
	public static function run(): Bool {
		#if nodejs
		final role: Null<String> = Sys.getEnv('APQ_TEST_CHILD');
		if (role == null || role == '') return false;
		function input(): String return sys.io.File.getContent(Sys.getEnv('APQ_TEST_CHILD_INPUT') ?? '');
		switch role {
			case 'prepare':
				final configs: Array<OracleConfig> = [ for (c in TestChildDocumentParser.parse(input()).configs ?? []) oracleConfig(c) ];
				final ready: Array<OracleConfig> = OracleGeneration.prepare(configs).oracles;
				OracleGeneration.release(ready);
				final unavailable: Array<JValue> = [ for (c in ready) {
					final why: Null<String> = c.unavailable;
					why == null ? JNull : JString(why);
				} ];
				sys.io.File.saveContent(
					Sys.getEnv('APQ_TEST_CHILD_OUTPUT') ?? '',
					JValueWriter.write(JArray(unavailable), JsonFormat.instance.compactWriteOptions)
				);
			case 'spawn':
				ProcessSpawn.runAll(TestChildDocumentParser.parse(input()).jobs ?? [], 1024 * 1024, 2);
			case 'bounded-run':
				final runs: Array<ProcessRun> = ProcessSpawn.runAll(
					TestChildDocumentParser.parse(input()).jobs ?? [], 1024 * 1024, 2, false, childBound(), childSilence()
				);
				sys.io.File.saveContent(Sys.getEnv('APQ_TEST_CHILD_OUTPUT') ?? '', runsText(runs));
			case 'flood':
				// a transcript printed and the process ended straight after, as utest's report ends it
				Sys.print(input());
				Sys.exit(0);
			case 'bounded-pending':
				final runs: Array<ProcessRun> = ProcessSpawn.startAll(
					TestChildDocumentParser.parse(input()).jobs ?? [], 1024 * 1024, 2, childBound(), childSilence()
				)
					.await();
				sys.io.File.saveContent(Sys.getEnv('APQ_TEST_CHILD_OUTPUT') ?? '', runsText(runs));
			case 'lint-warn':
				dev.LintWarn.main([]);
			case _:
				throw new haxe.Exception('unknown APQ_TEST_CHILD role "$role"');
		}
		return true;
		#else
		return false;
		#end
	}

	#if nodejs
	/**
	 * Run the child `role` (`bounded-run` or `bounded-pending`) in `dir` over one job that stops its own driver — a
	 * stopped process takes no signal but SIGKILL, the wedge a test can make on purpose — with the driver bounded by
	 * `bound` ms, and answer the runs it wrote, or null when it wrote none before `WEDGE_DEADLINE` ms, when this process
	 * kills it. A driver still stopped then is killed too, so nothing is left behind. With `bound` 0 the batch also holds an
	 * idle-only job, and only the driver's silence, past `silence` ms, ends it.
	 */
	public static function wedge(role: String, dir: String, bound: Int, ?silence: Int): Null<Array<ProcessRun>> {
		final jobs: Array<SpawnJob> = [{ args: [], cwd: dir, shell: 'echo $$PPID > driver.txt; kill -STOP $$PPID' }];
		if (bound == 0) {
			jobs[0].timeout = ProcessSpawn.IDLE_ONLY;
			jobs[0].idle = 1000;
			jobs.push({ args: [], shell: 'true', timeout: 1000 });
		}
		sys.io.File.saveContent('$dir/jobs.json', jobsText(jobs));
		final env: Dynamic = js.Syntax.code('Object.assign({}, process.env)');
		env.TMPDIR = dir;
		env.TMP = dir;
		env.TEMP = dir;
		env.APQ_TEST_CHILD = role;
		env.APQ_TEST_CHILD_INPUT = '$dir/jobs.json';
		env.APQ_TEST_CHILD_OUTPUT = '$dir/runs.json';
		env.APQ_TEST_CHILD_BOUND = '$bound';
		env.APQ_TEST_CHILD_SILENCE = silence == null ? '' : '$silence';
		js.node.ChildProcess.spawnSync(js.Node.process.execPath, [js.Syntax.code('process.argv[1]')], {
			env: env,
			stdio: 'ignore',
			timeout: WEDGE_DEADLINE,
			killSignal: 'SIGKILL'
		});
		final pid: String = try sys.io.File.getContent('$dir/driver.txt') catch (exception: haxe.Exception) '';
		final driver: Null<Int> = Std.parseInt(pid.trim());
		if (driver != null && stopped(driver)) {
			js.Syntax.code('process.kill({0}, "SIGKILL")', driver);
			return null;
		}
		final written: Null<Array<ChildRun>> = try
			TestChildDocumentParser.parse(sys.io.File.getContent('$dir/runs.json')).runs
		catch (exception: haxe.Exception)
			null;
		return written?.map(processRun);
	}

	/** The input file of a `spawn`, `bounded-run` or `bounded-pending` child: the jobs it runs. */
	public static function jobsText(jobs: Array<SpawnJob>): String {
		return TestChildDocumentWriter.write({ jobs: jobs }, JsonFormat.instance.compactWriteOptions);
	}

	/** The input file of a `prepare` child: the configurations it prepares. */
	public static function configsText(configs: Array<OracleConfig>): String {
		return TestChildDocumentWriter.write({ configs: configs.map(childConfig) }, JsonFormat.instance.compactWriteOptions);
	}

	/** The output file of a `bounded-run` or `bounded-pending` child: the runs it answers. */
	private static function runsText(runs: Array<ProcessRun>): String {
		final written: Array<ChildRun> = runs.map(r -> {
			status: r.status,
			out: r.out,
			err: r.err,
			failure: r.failure,
			overflowed: r.overflowed,
			cancelled: r.cancelled,
			unstarted: r.unstarted
		});
		return TestChildDocumentWriter.write({ runs: written }, JsonFormat.instance.compactWriteOptions);
	}

	/** The run `r` was written as. */
	private static function processRun(r: ChildRun): ProcessRun {
		return {
			status: r.status,
			out: r.out,
			err: r.err,
			failure: r.failure,
			overflowed: r.overflowed,
			cancelled: r.cancelled,
			unstarted: r.unstarted
		};
	}

	/** Configuration `c` as a child reads it: every key but the run's own memo. */
	private static function childConfig(c: OracleConfig): ChildOracleConfig {
		final generate: Null<OracleGenerate> = c.generate;
		return {
			hxml: c.hxml,
			dir: c.dir,
			defines: c.defines,
			generate: generate == null ? null : {
				command: generate.command,
				root: generate.root,
				inputs: generate.inputs,
				probeDir: generate.probeDir
			},
			unavailable: c.unavailable,
			raced: c.raced,
			modules: c.modules
		};
	}

	/** The configuration `c` was written from. */
	private static function oracleConfig(c: ChildOracleConfig): OracleConfig {
		final generate: Null<ChildOracleGenerate> = c.generate;
		return {
			hxml: c.hxml,
			dir: c.dir,
			defines: c.defines,
			generate: generate == null ? null : {
				command: generate.command,
				root: generate.root,
				inputs: generate.inputs,
				probeDir: generate.probeDir
			},
			unavailable: c.unavailable,
			raced: c.raced,
			modules: c.modules
		};
	}

	/** The driver bound `APQ_TEST_CHILD_BOUND` names, in milliseconds. */
	private static function childBound(): Int {
		final bound: Null<Int> = Std.parseInt(Sys.getEnv('APQ_TEST_CHILD_BOUND') ?? '');
		if (bound == null) throw new haxe.Exception('APQ_TEST_CHILD_BOUND names no bound');
		return bound;
	}

	/** The silence `APQ_TEST_CHILD_SILENCE` grants the driver, in milliseconds, or null for the batch's default. */
	private static function childSilence(): Null<Int> {
		return Std.parseInt(Sys.getEnv('APQ_TEST_CHILD_SILENCE') ?? '');
	}

	/** Whether `pid` is a stopped process — the wedged driver, never a process that took its pid over since. */
	private static function stopped(pid: Int): Bool {
		final res: Dynamic = js.node.ChildProcess.spawnSync('ps', ['-o', 'stat=', '-p', '$pid'], { encoding: 'utf8' });
		return res.stdout != null && '${res.stdout}'.trim().startsWith('T');
	}
	#end

}
