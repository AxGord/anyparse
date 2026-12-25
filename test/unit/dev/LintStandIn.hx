package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.Battery;
import dev.BatteryPlan;
import dev.BatteryPlanWriter;
import dev.GateTree;
import devkit.Cmd.cmd;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** The stand-in trees the lint-heap tests run the whole-tree lint sites on: a tree whose engine is a shell stub. */
@:nullSafety(Strict) final class LintStandIn {

	/**
	 * The stand-in's first line: it drops the Haxe default a dev tool names
	 * after the command, so a script reads `$1 $2…` as the call's own words.
	 */
	public static final HAXE_DEFAULT_DROPPED: String =
		'cmd="$$1"; shift; if [ "$$1" = --lang-default ]; then shift 2; fi; set -- "$$cmd" "$$@"\n';

	/**
	 * `tree`, created with `stub` as its `bin/apq` launcher.
	 */
	public static function engine(tree: String, stub: String): String {
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		File.saveContent(Path.join([tree, 'bin/apq']), stub);
		return tree;
	}

	/** Run the battery's lint row on `tree`, its work and cache directories under `dir`: the branch's exit status. */
	public static function batteryLint(dir: TempDir, tree: String): Int {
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
			jvmOff: true,
			jvmFull: false,
			run: 'r',
			ownLease: false
		};
		File.saveContent(Path.join([work, 'plan.json']), BatteryPlanWriter.write(plan, JsonFormat.instance.compactWriteOptions));
		return Battery.main(['--rows', 'lint', '--plan', Path.join([work, 'plan.json'])]);
	}

	/** A slice gate's tree: a git repository with one commit, its logs beside it, and `stub` as its engine. */
	public static function gate(dir: TempDir, stub: String): GateTree {
		final tree: String = engine(dir.file('tree'), stub);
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
