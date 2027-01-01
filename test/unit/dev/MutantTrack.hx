package unit.dev;

import dev.MutationSlot;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * A generated mutant's track run in a real slot over a composed build. The build is a script that keeps the suite runner's
 * contract: it runs the tests its `APQ_TEST` names in that order, and ends at the first red one when `APQ_TEST_FAIL_FAST` asks for
 * it.
 */
@:nullSafety(Strict) final class MutantTrack {

	public static final CHEAP_CLASS: String = 'unit.a.CheapTest';
	public static final CHEAP: String = '$CHEAP_CLASS.testRed';
	public static final COSTLY: String = 'unit.b.CostlyTest.testSlow';

	private static final BOTH: String = '$COSTLY,$CHEAP';

	/** What the two classes took, the one named first in `BOTH` the costly one. */
	private static final TIMES: String = '9000\t3\tunit.b.CostlyTest\n40\t2\tunit.a.CheapTest\n';

	private static final RUNNER: String = [
		'const fs = require("node:fs");',
		'const side = process.env.APQ_MUTANT ? "mutant" : "base";',
		'const red = fs.readFileSync(__dirname + "/red." + side, "utf8").split("\\n");',
		'const asked = process.env.APQ_TEST.split(",").map(t => t.replace(/^test(-exact)?:/, ""));',
		'const ran = [], failed = [];',
		'for (const test of asked) {',
		'  ran.push(test);',
		'  if (!red.includes(test)) continue;',
		'  failed.push(test);',
		'  if (process.env.APQ_TEST_FAIL_FAST) break;',
		'}',
		'fs.appendFileSync(__dirname + "/runs." + side, ran.join(" ") + "\\n");',
		'fs.appendFileSync(__dirname + "/tree." + side, fs.readFileSync("a.txt", "utf8"));',
		'if (fs.existsSync(__dirname + "/spoil." + side)) fs.writeFileSync("a.txt", "c\\n");',
		'const progress = process.env.${MutationSlot.PROGRESS_VAR};',
		'if (progress) fs.copyFileSync(progress, __dirname + "/progress." + side);',
		'const rows = failed.flatMap(t => [t.slice(0, t.lastIndexOf(".")), "  " + t.slice(t.lastIndexOf(".") + 1) '
			+ '+ ": FAILURE F", "    line: 1, red"]);',
		'console.log(["tests executed: " + ran.length, "assertations: " + ran.length, "successes: " + (ran.length - failed.length),',
		'  "errors: 0", "failures: " + failed.length, "warnings: 0", "execution time: 0.01", "",',
		'  failed.length ? "results: FAILED (success: false)" : "results: ALL TESTS OK (success: true)"].concat(rows).join("\\n"));',
		'const report = { runs: [{ executed: ran.length, assertions: ran.length, successes: ran.length - failed.length, '
			+ 'failures: failed.length,',
		'  errors: 0, warnings: 0, ok: !failed.length, noTests: false, fixtures: failed.map(name => ({ name, diagnostics: [] })) }] };',
		'if (!fs.existsSync(__dirname + "/unreported")) fs.writeFileSync(process.env.APQ_MUTATION_FIXTURE_REPORT, JSON.stringify(report));',
		'if (fs.existsSync(__dirname + "/hang." + side)) setInterval(() => {}, 1000);',
		'process.exitCode = failed.length ? 1 : 0;'
	].join('\n');

	/**
	 * The verdict of the last of the tracks `names` (`F` alone when absent) run in a slot over the composed build, or each over a
	 * build of its `own`: `red` are the tests their mutant breaks, `redBase` the ones red without it, `expected` what they expect
	 * by name, `filter` and `killers` the tests they run (the two classes, and the test of each, when absent), `first` the fixture an
	 * earlier run of `F` ended at, and `marks` what the runner does besides: `spoil.<side>` leaves the tree of that side changed,
	 * `hang.<side>` never ends after its report, `unreported` writes no fixture report.
	 */
	public static function track(
		dir: TempDir, facts: {
			red: Array<String>,
			?redBase: Array<String>,
			?expected: String,
			?first: String,
			?names: Array<String>,
			?marks: Array<String>,
			?filter: String,
			?killers: String,
			?own: Bool
		}
	): String {
		final root: String = dir.file('work');
		final schema: String = dir.file('schema');
		final redBase: Array<String> = facts.redBase ?? [];
		final names: Array<String> = facts.names ?? ['F'];
		SlotWorkroot.oneTrack(root, 'F');
		SlotWorkroot.slotFiles(root, [ for (name in names) {
			name: name,
			patch: '$root/F.patch',
			filter: facts.filter ?? '$CHEAP_CLASS,unit.b.CostlyTest',
			expected: facts.expected ?? '',
			killers: facts.killers ?? BOTH
		} ], '${js.Node.process.pid}');
		FileSystem.createDirectory(schema);
		final marks: Array<String> = facts.marks ?? [];
		for (mark in marks) File.saveContent('$schema/$mark', '');
		if (facts.own != true) File.saveContent('$root/${MutationSlot.SCHEMA}', schema);
		for (file => text in [
			'$root/${MutationSlot.KILLER_FIRST}' => '',
			'$root/${MutationSlot.CLASS_TIMES}' => TIMES,
			MutationSlot.firstOf(root, 'F') => facts.first ?? '',
			'$schema/candidates' => names.join('\n'),
			'$schema/state' => 'ready\n',
			'$schema/map' => [ for (i => name in names) '$name ${i + 1}\n' ].join(''),
			'$schema/red.mutant' => facts.red.concat(redBase).join('\n'),
			'$schema/red.base' => redBase.join('\n'),
			'$schema/test.js' => RUNNER,
			'$schema/own.js' => 'require("$schema/test.js");\n'
		]) File.saveContent(file, text);
		final setting: String = 'APQ_MUTATION_FALLBACK_SLICES';
		final before: Null<String> = Sys.getEnv(setting);
		Sys.putEnv(setting, '2');
		CliFixture.always(() -> Sys.putEnv(setting, before), () -> SlotWorkroot.runWithNarrowCompiler(dir, root, '$schema/own.js'));
		return MutationSlot.readVerdict(root, names[names.length - 1])[0];
	}

	/** The tests of each run the script made with the mutant on (`mutant`) or off (`base`), in the order it ran them. */
	public static function runs(dir: TempDir, side: String): Array<Array<String>> {
		final log: String = dir.file('schema/runs.$side');
		return FileSystem.exists(log) ? File.getContent(log).trim().split('\n').map(line -> line.split(' ')) : [];
	}

	/** The detail beside the verdict of the track `F`. */
	public static function detail(dir: TempDir): String {
		return MutationSlot.readVerdict(dir.file('work'), 'F')[1];
	}

}
