package unit.dev;

import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * A suite of two shards of which the second ends at once and the first only when the pool was asked to shrink, under a pool
 * command that writes down what it is asked: a run that gives nothing back waits its bound out and asks nothing.
 */
@:nullSafety(Strict) final class ShardLease {

	/** The threads of the fake pool. */
	public static inline final BUDGET: Int = 4;

	/** The class of the shard that ends at once, beside the pinned two. */
	public static final QUICK: String = 'unit.more.QuickTest';

	/**
	 * The fake runner. The shard of the pinned classes starts its test `STANDS_VAR` milliseconds after `ASKED_VAR`'s file names a
	 * shrink, or after its bound, and ends a while later, so a watch sees the start first. With `DYING_VAR` set there is a class
	 * more, whose shard starts its test and dies.
	 */
	public static final RUNNER: String = "const fs = require('fs');
const env = process.env;
const classes = ['unit.grammar.haxe.HxFormatterCorpusTest', 'unit.cli.ApqDxTier5CliTest', 'unit.more.QuickTest'];
if (env.FAKE_DYING) classes.push('unit.more.DyingTest');
const start = test => {
  if (env.APQ_TEST_PROGRESS) fs.writeFileSync(env.APQ_TEST_PROGRESS, test);
};
const report = n => {
  if (env.APQ_TEST_TIMING) fs.writeFileSync(env.APQ_TEST_TIMING, '1\\t1\\tunit.Fake\\n');
  console.log('tests executed: ' + n + '\\nassertations: ' + n + '\\nsuccesses: ' + n);
  console.log('errors: 0\\nfailures: 0\\nwarnings: 0\\n\\nresults: ALL TESTS OK (success: true)');
};
const asked = () => fs.existsSync(env.FAKE_ASKED) && fs.readFileSync(env.FAKE_ASKED, 'utf8').includes('--shrink');
const filter = env.APQ_TEST || '';
if (process.argv.includes('--list-classes')) {
  console.log(classes.join('\\n'));
} else if (filter.includes('DyingTest')) {
  start('unit.Dying.test');
  process.exitCode = 1;
} else if (filter.includes('QuickTest')) {
  start('unit.Quick.test');
  report(1);
} else {
  const since = Date.now();
  const look = setInterval(() => {
    if (!asked() && Date.now() - since <= 8000) return;
    clearInterval(look);
    setTimeout(() => {
      start('unit.Slow.test');
      setTimeout(() => report(2), 300);
    }, Number(env.FAKE_STANDS || 0));
  }, 50);
}
";

	/** The variable that names the file the pool command writes to. */
	public static final ASKED_VAR: String = 'FAKE_ASKED';

	/** The variable that names the milliseconds the slow shard still runs after the shrink. */
	public static final STANDS_VAR: String = 'FAKE_STANDS';

	/** The variable that, set, adds the class whose shard dies. */
	public static final DYING_VAR: String = 'FAKE_DYING';

	/** What the pool command was asked while `body` ran under a lease of two threads in `dir`; it answers a shrink with `status`. */
	public static function asked(dir: TempDir, status: Int, body: () -> Void): Array<String> {
		final root: String = dir.file('plugin');
		final script: String = Path.join([root, 'scripts/wf-run']);
		final log: String = dir.file('asked.log');
		FileSystem.createDirectory(Path.directory(script));
		File.saveContent(script, [
			'#!/bin/sh',
			'echo "$$*" >> "$log"',
			'[ "$$1" = --status ] && { echo "pool /p: budget $BUDGET, held 2, load 1"; exit 0; }',
			'exit $status',
			''
		].join('\n'));
		js.node.Fs.chmodSync(script, '755');
		CliFixture.withEnvironment([
			'WF_PLUGIN_ROOT' => root,
			'WF_LEASE_ID' => 'lease-7',
			'WF_THREADS' => '2',
			'ANYPARSE_BLAST_CACHE' => dir.file('cache'),
			'APQ_SUITE_NO_FIXTURE_CACHE' => '1',
			ASKED_VAR => log
		], body);
		return FileSystem.exists(log) ? File.getContent(log).rtrim().split('\n').filter(line -> line != '--status') : [];
	}

}
