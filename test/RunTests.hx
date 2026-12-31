import dev.ShardFilter;
import devkit.MachineMemory;
import testkit.MutationFixtureRecording;
import testkit.ReachRecorder;
import testkit.TestRegistry;
import unit.cli.ScratchRoot;
import utest.Runner;

using StringTools;

/**
 * Entry point for the test suite.
 *
 * The registration layer is GENERATED: `testkit.TestRegistry` is built by
 * `testkit.TestDiscovery`, which walks every package under `test/` and
 * registers each `utest.Test` subclass that carries a fixture. This file
 * used to carry one hand-written `addCase(new X())` per class, plus its
 * import, and a forgotten line there was a test that
 * silently never ran, with nothing in the transcript to say so.
 *
 * What is NOT generated is everything below: the `APQ_TEST` filter, the
 * quiet reporter, the per-test stdout buffering and the executed-count
 * line the gates parse. Those are harness, and they are the reason this
 * class exists at all.
 */
class RunTests {

	public static function main(): Void {
		// utest's report ends the process with `process.exit` right after printing, and where a pipe is written
		// asynchronously (macOS) that drops whatever the pipe had not taken yet: a reader through a pipe got a failure
		// list cut off mid-name. Blocking writes make a piped transcript as whole as one redirected to a file.
		js.Syntax.code(
			'for (const s of [process.stdout, process.stderr]) if (s._handle && s._handle.setBlocking) s._handle.setBlocking(true)'
		);
		// before the child roles: a child process of a recording run records for the test that started it
		final reach: Null<ReachRecorder> = ReachRecorder.install();
		// before the private temp root: a child shares its parent test's scratch, where the fixtures live
		final fixturePath: Null<String> = MutationFixtureRecording.takePath();
		if (testkit.TestChild.run()) return;
		if (listing()) return;
		// Every fixture path this suite writes is built from a process-local counter and a
		// millisecond clock, so two suite processes started together — a parallel mutation-arm
		// sweep, a `dev shard` shard set, a second worker on the same machine — generate the
		// SAME names under one shared `$TMPDIR` and delete each other's files mid-test. A private
		// temp root per process is what keeps them apart. A COMPLETED run leaves nothing at
		// all where the old scheme accumulated; an INTERRUPTED one leaves one claimed directory
		// holding whatever fixtures were live, and `devkit.TmpLifecycle` reaps that once this pid
		// is gone. The same call switches git signing off for every fixture's `git` child.
		final scratch: String = ScratchRoot.isolateTempDir();
		// A test answers the same on every host: the machine's memory bounds only a test that declares one (`DeclaredMemory`).
		// After the child roles: a child keeps the declaration of the test that started it.
		Sys.putEnv(MachineMemory.VAR, '0');
		final runner: Runner = new Runner();

		registerCases(runner);
		// Quiet by DEFAULT. utest's own default is `ShowSuccessResultsWithNoErrors`,
		// which prints one line per passing method: on this suite that is thousands of
		// lines against the six-line summary every gate actually reads. For a delegated
		// run that single difference dominates the whole token cost, so the listing is
		// off unless asked for.
		//
		// `NeverShowSuccessResults` drops ONLY the passing lines — `ReportTools.skipResult`
		// returns false for `!stats.isOk`, so every failure, error and warning still
		// prints in full, with its message and stack.
		//
		// `AlwaysShowHeader` is LOAD-BEARING and not decoration: under the default
		// `ShowHeaderWithResults`, `ReportTools.hasHeader` returns FALSE for a green run
		// once success results are hidden — the summary the gates grep would vanish with
		// the noise. Passing it explicitly is what keeps `successes:` / `errors:` /
		// `failures:` on stdout.
		//
		// `APQ_TEST_VERBOSE=1` restores the per-method listing for a human reading one run.
		// A passing test's own stdout is noise. The CLI e2e tests drive `Cli.run`,
		// which prints progress and summaries; on a green suite that is output nobody
		// reads, and for a delegated run it is pure token cost. Buffer each test's
		// stdout and DISCARD it when the test passes; a test with any non-Success
		// assertation gets its buffer flushed verbatim, so a failure keeps the context
		// that explains it.
		//
		// Only stdout is interceptable. `Sys.stderr()` on hxnodejs writes a RAW FD and
		// bypasses `process.stderr.write` entirely: patching both captures every byte of
		// stdout and none of stderr. That half can only be dropped at the shell
		// (`2>/dev/null`), which is why the protocol says so rather than this code
		// pretending to handle it.
		final verbose: Bool = Sys.getEnv('APQ_TEST_VERBOSE') != null;
		#if nodejs
		if (!verbose) {
			final out = js.Node.process.stdout;
			final passThrough: Dynamic = untyped out.write;
			var buffer: Null<StringBuf> = null;
			untyped out.write = function(chunk: Dynamic, ?enc: Dynamic, ?cb: Dynamic): Bool {
				final buf: Null<StringBuf> = buffer;
				if (buf == null) return passThrough.call(out, chunk, enc, cb);
				buf.add(Std.string(chunk));
				if (cb != null) cb();
				return true;
			};
			runner.onTestStart.add(function(_): Void buffer = new StringBuf());
			runner.onTestComplete.add(h -> {
				final buf: Null<StringBuf> = buffer;
				buffer = null;
				if (buf == null) return;
				for (a in h.results) switch a {
					case Success(_), Ignore(_):
					case _:
						passThrough.call(out, buf.toString(), null, null);
						return;
				}
			});
		}
		#end
		// utest's own end-of-run block carries assertions but no test total, and
		// the quiet reporter prints no row for a passing test — so a green
		// transcript used to carry NO countable test count at all: its reader
		// counted `0 tests / 0 assertions` off one and
		// the shard runner hard-failed on that zero. Emit the total here,
		// counted off the runner's own completion events rather than off
		// `runner.length`, so a run that dies mid-way prints neither this line
		// nor utest's block and the transcript stays visibly UNCOUNTABLE instead
		// of reporting a plausible registered-fixture number.
		//
		// Registered before `Report.create` on purpose: the report's own
		// `onComplete` handler calls `process.exit` from inside the dispatch, so
		// a listener added after it never runs.
		var executed: Int = 0;
		runner.onTestComplete.add(_ -> executed++);
		runner.onComplete.add(_ -> Sys.println('tests executed: $executed'));
		MutationFixtureRecording.follow(runner, fixturePath, () -> executed);
		final timingPath: Null<String> = Sys.getEnv('APQ_TEST_TIMING');
		// a runner a test starts would write its own rows there, and `dev shard` reads the file as the end of this run
		Sys.putEnv('APQ_TEST_TIMING', '');
		if (timingPath != null && timingPath != '') recordTimings(runner, timingPath);
		recordProgress(runner);
		reach?.follow(runner);
		// Registered here for the same reason as the line above: `Report.create`'s own
		// `onComplete` handler exits the process from inside the dispatch, so a scratch
		// teardown added after it would never run. `removeScratchRoot` rather than `removeDir`
		// because this argument is a recursive delete: it refuses any path that is not a claimed
		// `apq-suite.` root. Guarded because `Dispatcher.dispatch` catches only its own
		// `EventException` — a vanished entry or an `EPERM` inside the removal would abort the
		// remaining handlers and take the `successes:` / `failures:` block with it, so a cleanup
		// hiccup would reach every gate as an UNCOUNTABLE transcript. The scratch root is
		// reapable; the report is not reproducible.
		runner.onComplete.add(_ -> try ScratchRoot.removeScratchRoot(scratch) catch (_exception: haxe.Exception) {});
		utest.ui.Report.create(runner, verbose ? AlwaysShowSuccessResults : NeverShowSuccessResults, AlwaysShowHeader);
		// after the report: the test that ends the run is counted by it first
		stopAtFirstFailure(runner);
		runner.run();
	}

	/**
	 * `--list-classes` / `--list-dead` / `--list-bases` / `--list-pins` /
	 * `--list-arms` print one view of the generated registry and exit before a
	 * single fixture runs.
	 *
	 * `dev shard` deals its shard plan off the first of them, so the
	 * class list a shard is filtered by is the one the runner will actually
	 * register. Nothing re-derives that list by parsing a source file — the
	 * generated registry is the only place it exists. With `--with-tests`
	 * each class is followed by a tab and the number of its tests.
	 */
	private static function listing(): Bool {
		final args: Array<String> = Sys.args();
		final lines: Null<Array<String>> = if (args.contains('--list-classes'))
			args.contains('--with-tests') ? countedClasses() : TestRegistry.classNames();
		else if (args.contains('--list-dead'))
			TestRegistry.deadTests();
		else if (args.contains('--list-bases'))
			TestRegistry.baseClasses();
		else if (args.contains('--list-pins'))
			TestRegistry.pins();
		else if (args.contains('--list-arms'))
			TestRegistry.arms();
		else if (args.contains('--list-claims'))
			TestRegistry.claims();
		else if (args.contains('--list-deferred'))
			TestRegistry.deferredArms();
		else
			null;
		if (lines == null) return false;
		for (line in lines) Sys.println(line);
		return true;
	}

	/**
	 * `APQ_TEST_TIMING=<path>`: write each class's in-suite wall time to `<path>` as `<ms>\t<tests>\t<class>` rows,
	 * slowest first. A class is charged the time from the previous test's completion to each of its own, so its
	 * `setupClass`, its per-test setup/teardown and any wait on a child process all land on it. In-suite, not isolated:
	 * this is the number `ShardPlan` balances on.
	 */
	private static function recordTimings(runner: Runner, path: String): Void {
		final millis: Map<String, Float> = [];
		final counts: Map<String, Int> = [];
		var last: Float = haxe.Timer.stamp();
		runner.onTestComplete.add(h -> {
			final now: Float = haxe.Timer.stamp();
			final cls: String = Type.getClassName(Type.getClass(h.fixture.target));
			millis[cls] = (millis[cls] ?? 0.0) + (now - last) * 1000;
			counts[cls] = (counts[cls] ?? 0) + 1;
			last = now;
		});
		runner.onComplete.add(_ -> {
			final classes: Array<String> = [ for (cls in millis.keys()) cls ];
			classes.sort((a, b) -> Reflect.compare(millis[b], millis[a]));
			sys.io.File.saveContent(path, classes.map(cls -> '${Math.round(millis[cls] ?? 0.0)}\t${counts[cls]}\t$cls\n').join(''));
		});
	}

	/** The methods of `testCase` utest runs as tests: every instance method named `test…` or `spec…`. */
	private static function testNames(testCase: utest.Test): Array<String> {
		return [
			for (name in Type.getInstanceFields(Type.getClass(testCase)))
				if ((name.startsWith('test') || name.startsWith('spec')) && Reflect.isFunction(Reflect.field(testCase, name))) name
		];
	}

	/**
	 * `APQ_TEST_PROGRESS=<path>`: rewrite `<path>` with `<class>.<method>` as each test starts, so a run that goes quiet leaves
	 * the test it stopped in — the file's modification time is its sign of life for `dev shard`'s watchdog.
	 */
	private static function recordProgress(runner: Runner): Void {
		final path: Null<String> = Sys.getEnv('APQ_TEST_PROGRESS');
		if (path == null || path == '') return;
		runner.onTestStart.add(
			h -> sys.io.File.saveContent(path, '${Type.getClassName(Type.getClass(h.fixture.target))}.${h.fixture.method}')
		);
	}

	/**
	 * `APQ_TEST_FAIL_FAST=1`: end the run at the first test that does not pass, with the report of what ran — the report's own
	 * handler ends the process. The variable is cleared for this process's children: a runner a test starts runs whole.
	 */
	private static function stopAtFirstFailure(runner: Runner): Void {
		final asked: Null<String> = Sys.getEnv(ShardFilter.FAIL_FAST_VAR);
		if (asked == null || asked == '') return;
		Sys.putEnv(ShardFilter.FAIL_FAST_VAR, '');
		runner.onProgress.add(progress -> for (assertation in progress.result.assertations)
			switch assertation {
				case Success(_), Ignore(_):
				case _:
					runner.onComplete.dispatch(runner);
					return;
			});
	}

	/**
	 * Register the cases of the suite with `runner`. `APQ_TEST` is a comma-separated filter for a fast inner loop: a token is a
	 * substring of a test class's fully qualified name, `<class>#<i>/<k>` one slice of a class's tests (`dev shard` deals a class
	 * heavier than a shard as several), and `test:<text>` the tests whose `<class>.<method>` contains `<text>` (`dev
	 * mutation-check --killer-first`); unset or empty, every case runs. A run that ends at its first red takes its classes in the
	 * order the filter names them, so the caller says which answer first; the tests of a class keep their order.
	 */
	private static function registerCases(runner: Runner): Void {
		final filterEnv: Null<String> = Sys.getEnv('APQ_TEST');
		final filters: Array<ShardToken> = filterEnv == null
			? [] : [ for (f in filterEnv.split(',')) if (f.trim() != '') ShardFilter.parse(f.trim()) ];
		if (filters.length == 0) {
			TestRegistry.addAll(testCase -> runner.addCase(testCase));
			return;
		}
		final failFast: Bool = (Sys.getEnv(ShardFilter.FAIL_FAST_VAR) ?? '') != '';
		final cases: Array<{ rank: Int, add: () -> Void }> = [];
		TestRegistry.addAll(testCase -> {
			final className: String = Type.getClassName(Type.getClass(testCase));
			final all: Array<String> = testNames(testCase);
			final names: Null<Array<String>> = ShardFilter.selected(className, all, filters);
			if (names != null && names.length == 0) return;
			cases.push({
				rank: failFast ? ShardFilter.rank(className, all, filters) : 0,
				add: names == null
					? () -> runner.addCase(testCase)
					: () ->
						runner.addCase(
							testCase, 'setup', 'teardown', 'test',
							new EReg('^${EReg.escape(className)}\\.(${names.map(EReg.escape).join('|')})$', '')
						)
			});
		});
		// stable: a class keeps the registry's place among those of its rank
		cases.sort((a, b) -> a.rank - b.rank);
		for (entry in cases) entry.add();
	}

	/** A `<class>\t<tests>` row per registered class: the tests a slice of it is taken from (`ShardFilter.selected`). */
	private static function countedClasses(): Array<String> {
		final rows: Array<String> = [];
		TestRegistry.addAll(testCase -> rows.push('${Type.getClassName(Type.getClass(testCase))}\t${testNames(testCase).length}'));
		return rows;
	}

}
