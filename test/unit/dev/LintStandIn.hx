package unit.dev;

import anyparse.grammar.json.JsonFormat;
import dev.Battery;
import dev.BatteryPlan;
import dev.BatteryPlanWriter;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

/** The stand-in trees the lint-heap tests run the whole-tree lint sites on: a tree whose engine is a shell stub. */
@:nullSafety(Strict) final class LintStandIn {

	/** `tree`, created with `stub` as its `bin/hxq` engine. */
	public static function engine(tree: String, stub: String): String {
		FileSystem.createDirectory(Path.join([tree, 'bin']));
		File.saveContent(Path.join([tree, 'bin/hxq']), stub);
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
			jvmSkip: '--no-jvm',
			run: 'r',
			ownLease: false
		};
		File.saveContent(Path.join([work, 'plan.json']), BatteryPlanWriter.write(plan, JsonFormat.instance.compactWriteOptions));
		return Battery.main(['--rows', 'lint', '--plan', Path.join([work, 'plan.json'])]);
	}

}
