package testkit;

import anyparse.query.MutationSchema;
import haxe.io.Path;
import js.Node;
import sys.io.File;
import utest.Runner;

/**
 * The suite's side of a recording run of the composed mutation build (`dev mutation-arm --reach`): the one answer to
 * "which test was running when a switched member was called". Installed when `APQ_MUTANT_REACH` names a directory, it is
 * the function every switch hands its id to, and it writes `<id>\t<Class>.<method>` once per id and test into
 * `<pid>.tsv` there when the process exits. A call between two tests (a `setupClass`, a `teardownClass`) is credited to
 * the class that ended and to the class that starts, as `<Class>.(class)`; one before the first test to `(load)`. A child
 * process the suite starts records for the test that started it, named to it through `APQ_MUTANT_REACH_TEST`.
 */
@:nullSafety(Strict)
final class ReachRecorder {

	/** The environment variable naming, to a child process of the suite, the test it runs for. */
	public static final TEST_VAR: String = 'APQ_MUTANT_REACH_TEST';

	/** The test a call made before the first test is credited to. */
	public static final LOAD: String = '(load)';

	/** The method name of a call made between two tests of a class. */
	public static final CLASS_WIDE: String = '(class)';

	/** The epoch each id was last recorded in: a repeated call within one test costs one comparison. */
	private final _seen: Array<Int> = [];

	private final _rows: Array<String> = [];

	/** The ids called since the last test ended, credited once the next one starts. */
	private var _between: Array<Int> = [];

	private var _epoch: Int = 1;

	/** The class of the last test that started. */
	private var _lastClass: Null<String> = null;

	/** The test running now, or null between two tests. */
	private var _test: Null<String>;

	public function new(test: String) {
		_test = test;
	}

	/** Record that the member with switch id `id` was called now. */
	public function hit(id: Int): Void {
		if (_seen[id] == _epoch) return;
		_seen[id] = _epoch;
		final running: Null<String> = _test;
		if (running == null)
			_between.push(id)
		else
			_rows.push('$id\t$running');
	}

	/** Test `method` of class `cls` starts: what was called since the last test is credited to both classes. */
	public function enter(cls: String, method: String): Void {
		credit(cls);
		_test = '$cls.$method';
		_lastClass = cls;
		_epoch++;
	}

	/** The running test ended. */
	public function leave(): Void {
		_test = null;
		_epoch++;
	}

	/** The rows recorded so far, one per line, the calls since the last test credited to its class. */
	public function text(): String {
		credit(null);
		return _rows.map(row -> '$row\n').join('');
	}

	/** Follow `runner`: each test it starts is the one calls are credited to, and the one a child process it spawns runs for. */
	public function follow(runner: Runner): Void {
		runner.onTestStart.add(h -> {
			final type: Null<Class<{}>> = Type.getClass(h.fixture.target);
			final cls: String = type == null ? '' : Type.getClassName(type);
			enter(cls, h.fixture.method);
			Sys.putEnv(TEST_VAR, '$cls.${h.fixture.method}');
		});
		runner.onTestComplete.add(_ -> leave());
	}

	/** Credit the calls made since the last test ended to its class and to `next`. */
	private function credit(next: Null<String>): Void {
		for (cls in [_lastClass, next]) if (cls != null) for (id in _between) _rows.push('$id\t$cls.$CLASS_WIDE');
		_between = [];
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
