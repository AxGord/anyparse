package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.BaseLint;
import dev.Battery;
import dev.BatteryPlan;
import dev.BatteryPlanWriter;
import dev.GateLint;
import dev.GateTree;
import dev.LintHeap;
import dev.PostLand;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import devkit.Summary.Outcome;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/**
 * `dev.LintHeap` and the four whole-tree lint sites: each spawn runs its engine with the old-space flag, and each row names a heap death.
 */
@:nullSafety(Strict)
@:access(dev.GateLint)
@:access(dev.BaseLint)
final class LintHeapFlagTest extends Test {

	/** The stand-in engine of a site test: on `--all` it prints the node flags its environment carries, as one JSON string. */
	private static final STUB: String = 'case "$$*" in *--all*) printf \'["%s"]\' "$$HXQ_NODE_FLAGS";; *) printf \'[]\';; esac\n';

	/** The fatal line node writes when it runs out of heap. */
	private static final HEAP_TEXT: String = 'FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory';

	/**
	 * A whole-tree lint runs node with the old-space flag: the spawn's environment carries the shim's node flags, so the engine a lint
	 * of `src` and `test` runs is not held to node's default heap.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-SPAWN-DROPPED')
	public function testTheLintSpawnRunsNodeWithTheOldSpaceFlag(): Void {
		final probe: Command = Command.of(['sh', '-c', 'printf %s "$$${LintHeap.NODE_FLAGS_VAR}"']);
		Assert.isTrue(
			LintHeap.spawn(probe).run().out.indexOf('--max-old-space-size=') >= 0, 'the lint spawn runs node without an old-space flag'
		);
	}

	/**
	 * A lint that dies on the heap says so in its row, and a run that exits keeps its exit status.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-ROW-PLAIN')
	public function testAHeapDeathRowNamesTheHeapLimit(): Void {
		final dead: Result = new Result('sh', {
			status: null,
			out: '',
			err: 'FATAL ERROR: Reached heap limit Allocation failed - JavaScript heap out of memory',
			failure: '',
			overflowed: false
		});
		Assert.equals('killed by the node heap limit', LintHeap.endOf(dead));
		final exited: Result = new Result('sh', {
			status: 134,
			out: '',
			err: '',
			failure: '',
			overflowed: false
		});
		Assert.equals('exited 134', LintHeap.endOf(exited));
	}

	/**
	 * The base lint's command runs its engine with the old-space flag: the environment its spawn carries holds the shim's node flags.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-BASELINT-SITE')
	public function testTheBaseLintRunsItsEngineWithTheOldSpaceFlag(): Void {
		TempDir.with(dir -> {
			final tree: String = standIn(dir.file('base'));
			final out: String = BaseLint.command(tree, tree, dir.file('base.err')).run().out;
			Assert.isTrue(out.indexOf('--max-old-space-size=') >= 0, 'the base lint runs its engine without an old-space flag: $out');
		});
	}

	/**
	 * The gate's lint runs its engine with the old-space flag, through the shim of its own tree.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-GATELINT-SITE')
	public function testTheGateLintRunsItsEngineWithTheOldSpaceFlag(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = gateAt(dir);
			final out: String = new GateLint(gate).lintCommand(gate.tree, ['src'], false, dir.file('lint.json')).run().out;
			Assert.isTrue(out.indexOf('--max-old-space-size=') >= 0, 'the gate lint runs its engine without an old-space flag: $out');
		});
	}

	/**
	 * The post-land whole lint runs its engine with the old-space flag, and its report is the one the lint printed.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-POSTLAND-SITE')
	public function testThePostLandWholeLintRunsItsEngineWithTheOldSpaceFlag(): Void {
		TempDir.with(dir -> {
			final tree: String = standIn(dir.file('tree'));
			final cache: String = dir.file('cache');
			FileSystem.createDirectory(cache);
			final outcome: Outcome = PostLand.wholeLint(tree, 'abc', cache, tree);
			Assert.isTrue(outcome == Passed, 'the whole lint did not pass: $outcome');
			final snapshot: String = Path.join([cache, 'abc-anyparse.json']);
			Assert.isTrue(FileSystem.exists(snapshot), 'the whole lint left no report');
			Assert.isTrue(
				File.getContent(snapshot).indexOf('--max-old-space-size=') >= 0,
				'the post-land lint runs its engine without an old-space flag'
			);
		});
	}

	/**
	 * The battery's lint row runs its engine with the old-space flag, and its report is the one the lint printed.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-BATTERY-SITE')
	public function testTheBatteryLintRowRunsItsEngineWithTheOldSpaceFlag(): Void {
		TempDir.with(dir -> {
			final tree: String = standIn(dir.file('tree'));
			final work: String = dir.file('work');
			FileSystem.createDirectory(work);
			FileSystem.createDirectory(dir.file('cache'));
			final plan: BatteryPlan = {
				repo: tree,
				work: work,
				cache: dir.file('cache'),
				head: 'h1',
				base: null,
				baseSuite: null,
				only: [],
				shards: 1,
				quick: true,
				snapshot: false,
				allowBlast: false,
				allow: [],
				client: null,
				jvmSkip: '--no-jvm',
				run: 'r',
				ownLease: false
			};
			File.saveContent(dir.file('work/plan.json'), BatteryPlanWriter.write(plan, JsonFormat.instance.compactWriteOptions));
			Assert.equals(0, Battery.main(['--rows', 'lint', '--plan', dir.file('work/plan.json')]));
			final report: String = File.getContent(Path.join([work, 'lint-anyparse.json']));
			Assert.isTrue(
				report.indexOf('--max-old-space-size=') >= 0, 'the battery lint runs its engine without an old-space flag: $report'
			);
		});
	}

	/**
	 * A base lint killed on the heap names the heap limit, read off the standard error its command wrote beside the report.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-BASELINT-ROW')
	public function testABaseLintKilledOnTheHeapNamesIt(): Void {
		TempDir.with(dir -> {
			final report: String = dir.file('lint-base.json');
			File.saveContent(Path.withExtension(report, 'err'), HEAP_TEXT);
			final why: Null<String> = BaseLint.keep(
				new Result('lint', {
					status: 134,
					out: '',
					err: '',
					failure: '',
					overflowed: false
				}),
				'stamp', report, dir.file('cache')
			);
			Assert.isTrue(why != null && why.indexOf('killed by the node heap limit') >= 0, 'a base lint killed on the heap says so: $why');
		});
	}

	/**
	 * A gate's lint killed on the heap names the heap limit in its row, read off the standard error its logged command wrote.
	 */
	@:pin('control')
	@:killer('M-LINT-HEAP-GATELINT-ROW')
	public function testAGateLintKilledOnTheHeapNamesIt(): Void {
		TempDir.with(dir -> {
			final gate: GateTree = gateAt(dir);
			final out: String = dir.file('lint.json');
			File.saveContent(Path.withExtension(out, 'err'), HEAP_TEXT);
			final outcome: Outcome = new GateLint(gate).saveLint(
				new Result('lint', {
					status: 134,
					out: '',
					err: '',
					failure: '',
					overflowed: false
				}),
				gate.tree, out
			);
			switch outcome {
				case NotRun(why): Assert.isTrue(why.indexOf('killed by the node heap limit') >= 0, why);
				case _: Assert.fail('a gate lint killed on the heap passed');
			}
		});
	}

	/** A tree whose `bin/hxq` is the stand-in engine. */
	private static function standIn(tree: String): String {
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		File.saveContent(Path.join([tree, 'bin/hxq']), STUB);
		return tree;
	}

	/** A slice gate's tree: a git repository with one commit, its logs beside it, and the stand-in engine. */
	private static function gateAt(dir: TempDir): GateTree {
		final tree: String = standIn(dir.file('tree'));
		final logs: String = dir.file('logs');
		FileSystem.createDirectory(logs);
		FileSystem.createDirectory(Path.join([tree, 'src']));
		File.saveContent(Path.join([tree, 'src/Main.hx']), 'class Main {}\n');
		File.saveContent(Path.join([tree, 'bin/apq-js.hxml']), '');
		File.saveContent(Path.join([tree, 'bin/apq-js-common.hxml']), '');
		final git: Array<String> = ['-c', 'user.name=t', '-c', 'user.email=t@t'];
		cmd('git init -q -b main').at(tree).check();
		cmd('git add -A').at(tree).check();
		cmd('git $git commit -q -m base').at(tree).check();
		return new GateTree({
			tree: tree,
			logs: logs,
			baseline: false,
			frozen: [],
			infra: [],
			arms: [],
			allow: [],
			allowArms: [],
			noArms: false,
			threads: null,
			run: 'r'
		});
	}

}
