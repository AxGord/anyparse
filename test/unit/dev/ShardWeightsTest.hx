package unit.dev;

import dev.Shard;
import dev.ShardPlan;
import haxe.crypto.Sha256;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/**
 * Which class weights a `dev shard` run deals by, over a FAKE runner of a few classes whose cost each the test names: a green
 * run leaves what it measured where a run in another checkout finds it.
 */
@:nullSafety(Strict) final class ShardWeightsTest extends Test {

	/** The class that costs as much as all the others together, so a plan that knows it gives it a shard of its own. */
	private static final HEAVY: String = 'unit.fake.HeavyTest';

	private static final LIGHT: Array<String> = ['unit.fake.OneTest', 'unit.fake.ThreeTest', 'unit.fake.TwoTest'];

	/**
	 * The fake runner. A row of `costs` is a class, the milliseconds it takes and how many tests it has; one without the number is
	 * a runner that knows no `--with-tests`. It charges each class its filter selects tests of and is green, or ends red as the
	 * real one does when the filter selects none.
	 */
	private static final RUNNER: String = "const fs = require('fs'), path = require('path');
const costs = fs.readFileSync(path.join(__dirname, 'costs'), 'utf8').split('\\n').filter(l => l).map(l => l.split(' '));
const counted = process.argv.includes('--with-tests');
if (process.argv.includes('--list-classes')) {
  process.stdout.write(costs.map(c => (counted && c[2] ? c[0] + '\\t' + c[2] : c[0]) + '\\n').join(''));
} else {
  const tokens = process.env.APQ_TEST.split(',').map(t => t.split('#'));
  // a slice i/k takes each k-th test of its class from the i-th on
  const sliceOf = (tests, [i, k]) => Math.max(0, Math.ceil((tests - i) / k));
  const selected = c => tokens.filter(t => t[0] === c[0])
    .reduce((sum, t) => sum + sliceOf(Number(c[2] || 1), (t[1] || '0/1').split('/').map(Number)), 0);
  const rows = costs.map(c => [c[1], selected(c), c[0]]).filter(r => r[1] > 0);
  const ran = rows.reduce((sum, r) => sum + r[1], 0);
  if (ran === 0) process.exitCode = 1;
  else {
    fs.writeFileSync(process.env.APQ_TEST_TIMING, rows.map(r => r.join('\\t') + '\\n').join(''));
    process.stdout.write('tests executed: ' + ran + '\\nassertations: ' + ran + '\\nsuccesses: ' + ran
      + '\\nerrors: 0\\nfailures: 0\\nwarnings: 0\\nresults: (success: true)\\n');
  }
}
";

	/** What the replay program of the fake tree is built from; the store already holds the program, so nothing is built. */
	private static final REPLAY_SOURCE: String = 'the replay source';

	/** A checkout that ran nothing, and one whose own weights are of an older run, plan by the run another checkout made last. */
	@:pin('control')
	@:killer('M-SHARD-SHARED-WEIGHTS-UNREAD', 'M-SHARD-SHARED-WEIGHTS-LAST')
	public function testARunInAFreshCheckoutDealsByWhatAnotherCheckoutMeasured(): Void {
		TempDir.with(dir -> {
			final store: String = storeIn(dir);
			final first: String = treeIn(dir, 'first');
			final fresh: String = treeIn(dir, 'fresh');
			final stale: String = treeIn(dir, 'stale');
			File.saveContent('$stale/${Shard.WEIGHTS}', '1\t1\t$HEAVY\n');
			Assert.isTrue(besideHeavy(fresh, store).length > 0, 'a plan that knows no weight takes the heavy class for a light one');
			Assert.equals(0, Shard.run(job(first, store, [])).status);
			Assert.same([], besideHeavy(fresh, store), 'the plan of a checkout that ran nothing knows the heavy class');
			Assert.same([], besideHeavy(stale, store), 'the last run over the store is newer than the tree\'s own');
		});
	}

	/**
	 * A run that replayed nothing measured other costs: it leaves them to
	 * its own tree alone, which plans by them while the store has none.
	 */
	@:pin('control')
	@:killer('M-SHARD-COLD-RUN-SHARES-WEIGHTS', 'M-SHARD-OWN-WEIGHTS-UNREAD')
	public function testARunThatReplayedNothingLeavesItsWeightsToItsOwnTree(): Void {
		TempDir.with(dir -> {
			final store: String = storeIn(dir);
			final cold: String = treeIn(dir, 'cold');
			FileSystem.deleteFile('$cold/test/testkit/FixtureCompileCache.hx');
			Assert.equals(0, Shard.run(job(cold, store, [])).status);
			Assert.isTrue(besideHeavy(treeIn(dir, 'fresh'), store).length > 0, 'another checkout knows nothing of it');
			Assert.same([], besideHeavy(cold, store), 'the tree itself plans by it');
		});
	}

	/** A subset of classes of one test each, which the store holds as of a thousand: no slice is cut that no test here would fill. */
	@:pin('control')
	@:killer('M-SHARD-CUTS-BY-STORED-COUNT')
	public function testACountAnotherCheckoutMeasuredCutsNoSlice(): Void {
		TempDir.with(dir -> {
			final only: Array<String> = [HEAVY].concat(LIGHT.slice(1));
			final store: String = storeIn(dir, ['3000\t1000\t$HEAVY'].concat(LIGHT.map(c -> '100\t1000\t$c')));
			final tree: String = treeIn(dir, 'tree', only.map(c -> '$c 100 1'));
			Assert.same(only, dealt(tree, store, only));
			final printed: Array<String> = [];
			Assert.equals(0, Shard.run(job(tree, store, printed, only)).status, printed.join('\n'));
		});
	}

	/** The store's count is one test and the tree's is four: the class is dealt as slices, each of which holds a test. */
	@:pin('control')
	@:killer('M-SHARD-LISTS-NO-COUNTS', 'M-SHARD-CUTS-BY-STORED-COUNT')
	public function testAHeavyClassIsCutByTheTestsItHasInThisTree(): Void {
		TempDir.with(dir -> {
			final only: Array<String> = [HEAVY].concat(LIGHT.slice(1));
			final store: String = storeIn(dir, ['3000\t1\t$HEAVY'].concat(LIGHT.map(c -> '100\t1\t$c')));
			final cut: Array<String> = [ for (i in 0...3) '$HEAVY#$i/3' ].concat(LIGHT.slice(1));
			final tree: String = treeIn(dir, 'tree', only.map(c -> '$c 100 4'));
			Assert.same(cut, dealt(tree, store, only));
			final printed: Array<String> = [];
			Assert.equals(0, Shard.run(job(tree, store, printed, only)).status, printed.join('\n'));
			final older: String = treeIn(dir, 'older', only.map(c -> '$c 100'));
			Assert.same(only, dealt(older, store, only), 'a runner that prints no counts');
		});
	}

	/** Classes that took no whole millisecond where they were measured are still dealt one to a shard. */
	@:pin('control')
	@:killer('M-SHARD-WEIGHTLESS-PILE')
	public function testClassesMeasuredAtNoCostLeaveNoShardEmpty(): Void {
		TempDir.with(dir -> {
			final store: String = storeIn(dir, LIGHT.map(c -> '0\t1\t$c'));
			final tree: String = treeIn(dir, 'tree', LIGHT.map(c -> '$c 0 1'));
			Assert.same(['0', '1', '2'], planOf(job(tree, store, [], LIGHT)).map(r -> r[0]));
		});
	}

	/** The classes the plan of `tree` puts on the shard of the heavy one, the pinned ones aside. */
	private static function besideHeavy(tree: String, store: Null<String>): Array<String> {
		final rows: Array<Array<String>> = planOf(job(tree, store, []));
		final shard: Array<String> = [ for (r in rows) if (r[1] == HEAVY) r[0] ];
		return [ for (r in rows) if (r[1] != HEAVY && shard.contains(r[0]) && !ShardPlan.STICKY_CLASSES.contains(r[1])) r[1] ];
	}

	/** A run of the suite of `tree` over two shards, or of the classes `only` over as many shards as there are. */
	private static function job(tree: String, store: Null<String>, printed: Array<String>, ?only: Array<String>): ShardJob {
		return {
			repo: tree,
			testJs: '$tree/fake.js',
			shards: only?.length ?? 2,
			verify: false,
			expect: null,
			planOnly: false,
			keep: false,
			timings: null,
			fixtureCache: store,
			print: printed.push,
			warn: printed.push,
			only: only
		};
	}

	/** A fixture-cache store in `dir` that holds the replay program of the fake trees, and the weights `rows` when given. */
	private static function storeIn(dir: TempDir, ?rows: Array<String>): String {
		final store: String = dir.file('store');
		FileSystem.createDirectory(store);
		final sum: String = Sha256.encode(REPLAY_SOURCE).substr(0, 16);
		File.saveContent('$store/fixture-cache-$sum.js', 'exports.lookup = () => null;\n');
		if (rows != null) File.saveContent('$store/suite-timings.tsv', rows.join('\n') + '\n');
		return store;
	}

	/** A checkout `name` in `dir` with the fake runner over the rows `costs`, and a test file per class. */
	private static function treeIn(dir: TempDir, name: String, ?costs: Array<String>): String {
		final tree: String = dir.file(name);
		for (sub in ['bin', 'test/testkit', 'test/unit']) FileSystem.createDirectory('$tree/$sub');
		File.saveContent('$tree/test/testkit/FixtureCompileCache.hx', REPLAY_SOURCE);
		File.saveContent('$tree/fake.js', RUNNER);
		final rows: Array<String> = costs
			?? ShardPlan.STICKY_CLASSES.map(c -> '$c 1').concat(['$HEAVY 3000']).concat(LIGHT.map(c -> '$c 1000'));
		File.saveContent('$tree/costs', rows.join('\n'));
		for (i in 0...rows.length) File.saveContent('$tree/test/unit/Fake${i}Test.hx', '');
		return tree;
	}

	/** The `<shard>`, `<class or slice>` rows of the plan of `asked`, which starts no shard. */
	private static function planOf(asked: ShardJob): Array<Array<String>> {
		final printed: Array<String> = [];
		asked.planOnly = true;
		asked.print = printed.push;
		asked.warn = printed.push;
		Assert.equals(0, Shard.run(asked).status, printed.join('\n'));
		final lead: String = '  plan: ';
		final plan: String = (printed.find(l -> l.startsWith(lead)) ?? '').substr(lead.length);
		final rows: Array<Array<String>> = File.getContent(plan).rtrim().split('\n').map(l -> l.split('\t'));
		CliFixture.removeDir(Path.directory(plan));
		return rows;
	}

	/** The classes and slices the plan of the classes `only` of `tree` deals, in the order it deals them. */
	private static function dealt(tree: String, store: String, only: Array<String>): Array<String> {
		return planOf(job(tree, store, [], only)).map(r -> r[1]);
	}

}
