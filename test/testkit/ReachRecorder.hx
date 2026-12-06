package testkit;

import dev.MutationSchema;
import haxe.io.Path;
import js.Node;
import sys.io.File;
import utest.Async;
import utest.Runner;

/**
 * The suite's side of a recording run of the composed mutation build (`dev mutation-arm --reach`): the one answer to
 * "which test was running when a switched member was called". Installed when `APQ_MUTANT_REACH` names a directory, it is
 * the function every switch hands its id to, and it writes `<id>\t<Class>.<method>` once per id and test into
 * `<pid>.tsv` there when the process exits. A call outside a test is credited to the class whose `setupClass`,
 * `teardownClass` or test ran last, as `<Class>.(class)`, one before any of them to `(load)`: which classes a process ran
 * before never decides whom such a call is credited to. It still decides whether a member behind a process-scoped cache
 * is called at all, so a map recorded over shards may name tests a one-process map does not. A child process the suite
 * starts records for the test or class hook that started it, named to it through `APQ_MUTANT_REACH_TEST`.
 */
@:nullSafety(Strict) final class ReachRecorder {

	/** The environment variable naming, to a child process of the suite, the test it runs for. */
	public static final TEST_VAR: String = 'APQ_MUTANT_REACH_TEST';

	/** The test a call made before the first test or class hook is credited to. */
	public static final LOAD: String = '(load)';

	/** The method name of a call made outside a test of a class. */
	public static final CLASS_WIDE: String = '(class)';

	/** The epoch each id was last recorded in: a repeated call within one test costs one comparison. */
	private final _seen: Array<Int> = [];

	private final _rows: Array<String> = [];

	private var _epoch: Int = 1;

	/** The class of the last test or class hook that started. */
	private var _class: Null<String> = null;

	/** What a call made now is credited to: the running test, else its class, else `(load)`. */
	private var _test: String;

	public function new(test: String) {
		_test = test;
	}

	/** Record that the member with switch id `id` was called now. */
	public function hit(id: Int): Void {
		if (_seen[id] == _epoch) return;
		_seen[id] = _epoch;
		_rows.push('$id\t$_test');
	}

	/** Test `method` of class `cls` starts. */
	public function enter(cls: String, method: String): Void {
		_class = cls;
		credit('$cls.$method');
	}

	/** The running test ended: what is called until the next test or class hook is its class's. */
	public function leave(): Void {
		final cls: Null<String> = _class;
		credit(cls == null ? LOAD : '$cls.$CLASS_WIDE');
	}

	/** A `setupClass` or `teardownClass` of class `cls` starts: what it calls is credited to that class. */
	public function inClass(cls: String): Void {
		_class = cls;
		credit('$cls.$CLASS_WIDE');
	}

	/** The rows recorded so far, one per line. */
	public function text(): String {
		return _rows.map(row -> '$row\n').join('');
	}

	/**
	 * Follow `runner`, its cases already added: each test and class hook it starts is the one calls are credited to, and the
	 * one a child process it spawns runs for.
	 */
	@:access(utest.Runner)
	public function follow(runner: Runner): Void {
		// utest dispatches no event around a class's own hooks, so they are wrapped where its runner keeps them
		for (cls => hooks in runner.iTestFixtures) around(cls, hooks);
		runner.onTestStart.add(h -> {
			final type: Null<Class<{}>> = Type.getClass(h.fixture.target);
			final cls: String = type == null ? '' : Type.getClassName(type);
			enter(cls, h.fixture.method);
			Sys.putEnv(TEST_VAR, '$cls.${h.fixture.method}');
		});
		runner.onTestComplete.add(_ -> leave());
	}

	/** Credit the calls made from now on to `test`. */
	private function credit(test: String): Void {
		if (test == _test) return;
		_test = test;
		_epoch++;
	}

	/** Credit what the class hooks of `cls` call to it, and name it to a child process they start. */
	private function around(cls: String, hooks: { var setupClass: Void -> Async; var teardownClass: Void -> Async; }): Void {
		hooks.setupClass = credited(cls, hooks.setupClass);
		hooks.teardownClass = credited(cls, hooks.teardownClass);
	}

	/** `hook` of class `cls`, crediting what it calls to `cls` and naming `cls` to a child process it starts. */
	private function credited(cls: String, hook: Void -> Async): Void -> Async {
		return () -> {
			inClass(cls);
			Sys.putEnv(TEST_VAR, '$cls.$CLASS_WIDE');
			return hook();
		};
	}

	/**
	 * The recorder of this process when the run records reach, installed as the switches' hook and set to write its rows
	 * when the process exits; null otherwise.
	 */
	public static function install(): Null<ReachRecorder> {
		final dir: Null<String> = Sys.getEnv(MutationSchema.REACH_VAR);
		if (dir == null || dir == '') return null;
		final inherited: Null<String> = Sys.getEnv(TEST_VAR);
		final recorder: ReachRecorder = new ReachRecorder(inherited == null || inherited == '' ? LOAD : inherited);
		final hook: Int -> Void = recorder.hit;
		js.Syntax.code('globalThis[{0}] = {1}', MutationSchema.REACH_HOOK, hook);
		final file: String = Path.join([dir, '${Node.process.pid}.tsv']);
		Node.process.on('exit', () -> File.saveContent(file, recorder.text()));
		return recorder;
	}

}
