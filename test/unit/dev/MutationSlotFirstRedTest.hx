package unit.dev;

import dev.MutationSlot;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * When the killer-first run of a generated mutant's track may end, and in which order it takes its fixtures. The runner is a
 * script that keeps the suite runner's contract: it runs the tests its `APQ_TEST` names in that order, and ends at the first
 * red one when `APQ_TEST_FAIL_FAST` asks for it.
 */
@:nullSafety(Strict) final class MutationSlotFirstRedTest extends Test {

	private static final CHEAP: String = 'unit.a.CheapTest.testRed';
	private static final COSTLY: String = 'unit.b.CostlyTest.testSlow';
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
		'process.exitCode = failed.length ? 1 : 0;'
	].join('\n');

	/** The cheap class goes first though the track names it last, and the costly one never starts. */
	@:pin('control')
	@:killer('M-SLOT-FIRST-RED-RUNS-ON', 'M-SLOT-CLASS-TIMES-UNREAD', 'M-KILLER-ORDER-NO-COST')
	public function testAGeneratedMutantsKillerRunEndsAtItsFirstRedFixture(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP, COSTLY] }));
			Assert.same([[CHEAP]], runs(dir, 'mutant'));
			Assert.same([[CHEAP]], runs(dir, 'base'));
		});
	}

	/** Nothing is left out for a mutant no fixture catches: every reached fixture, then every slice of the filter. */
	@:pin('guard')
	public function testAMutantNothingCatchesRunsEverything(): Void {
		TempDir.with(dir -> {
			Assert.equals('SURVIVED', track(dir, { red: [] }));
			final ran: Array<Array<String>> = runs(dir, 'mutant');
			Assert.same([CHEAP, COSTLY], ran[0]);
			Assert.equals(3, ran.length);
			Assert.same([], runs(dir, 'base'));
		});
	}

	/** A track that expects a failure by name proves it over every fixture it names. */
	@:pin('control')
	@:killer('M-SLOT-NAMED-TRACK-STOPS')
	public function testATrackExpectingAFailureByNameRunsWhole(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP, COSTLY], expected: CHEAP }));
			Assert.same([[COSTLY, CHEAP]], runs(dir, 'mutant'));
		});
	}

	/**
	 * A fixture red without the mutant ends no run: its class goes last and the run is repeated, in the tree of the track both
	 * times, while the question whether it is red by itself is asked of the tree without the patch.
	 */
	@:pin('control')
	@:killer('M-SLOT-RED-WITHOUT-UNASKED', 'M-SLOT-RED-WITHOUT-ON-PATCHED-TREE')
	public function testAFixtureRedWithoutTheMutantEndsNoRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [COSTLY], redBase: [CHEAP] }));
			Assert.same([[CHEAP], [COSTLY]], runs(dir, 'mutant'));
			Assert.same([[CHEAP], [COSTLY]], runs(dir, 'base'));
			Assert.equals('b\nb\n', File.getContent(dir.file('schema/tree.mutant')));
			Assert.equals('a\na\n', File.getContent(dir.file('schema/tree.base')));
		});
	}

	/** With no other red fixture the whole run answers, as it does for a track that never stops. */
	@:pin('control')
	@:killer('M-SLOT-STOPS-ON-KNOWN-RED')
	public function testAMutantRedOnlyWhereTheBaseIsRunsWhole(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [], redBase: [CHEAP] }));
			Assert.same([[CHEAP], [COSTLY, CHEAP], [COSTLY, CHEAP]], runs(dir, 'mutant'));
			Assert.same([[CHEAP]], runs(dir, 'base'), 'what is known to be red by itself is not asked again');
		});
	}

	/** The fixture an earlier gate's run of this mutant ended at goes first, whatever its class costs. */
	@:pin('control')
	@:killer('M-SLOT-PRIOR-KILLER-UNREAD', 'M-KILLER-ORDER-PRIOR-UNPLACED')
	public function testTheKillerOfAnEarlierRunGoesFirst(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP, COSTLY], first: COSTLY }));
			Assert.same([[COSTLY]], runs(dir, 'mutant'));
		});
	}

	/** Whether the prefix is green without a mutant is one question for every mutant that asks it. */
	public function testMutantsRunningTheSameFixturesAskOnceForTheTreeWithoutThem(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP], names: ['F', 'G'] }));
			Assert.same([[CHEAP], [CHEAP]], runs(dir, 'mutant'));
			Assert.same([[CHEAP]], runs(dir, 'base'));
		});
	}

	/** A red run that names no fixture has nothing to be asked without the mutant, so the whole run answers. */
	public function testARedRunNamingNoFixtureIsAnsweredByTheWholeRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP], marks: ['unreported'] }));
			Assert.same([[CHEAP], [COSTLY, CHEAP]], runs(dir, 'mutant'));
			Assert.same([], runs(dir, 'base'));
		});
	}

	/** Where the patch does not come off, nothing is known of the tree without it: no run ends early, and none is made there. */
	public function testATreeWhosePatchDoesNotComeOffEndsNoRun(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [CHEAP], marks: ['spoil.mutant'] }));
			Assert.same([[CHEAP], [COSTLY, CHEAP], [COSTLY, CHEAP]], runs(dir, 'mutant'));
			Assert.same([], runs(dir, 'base'));
		});
	}

	/** A tree the patch does not go back on is no longer the track's, so the track has no verdict of a run. */
	public function testATreeWhosePatchDoesNotGoBackOnFailsTheTrack(): Void {
		TempDir.with(dir -> {
			Assert.equals('RUN-FAIL', track(dir, { red: [CHEAP], marks: ['spoil.base'] }));
			Assert.stringContains('its patch was not re-applied', MutationSlot.readVerdict(dir.file('work'), 'F')[1]);
		});
	}

	/** Such a build holds its cut whatever the switch says, so nothing could be asked of it without the cut. */
	public function testATrackBuiltOnItsOwnRunsWhole(): Void {
		TempDir.with(dir -> {
			Assert.equals('KILLED', track(dir, { red: [], redBase: [CHEAP, COSTLY], own: true }));
			Assert.same([[COSTLY, CHEAP]], runs(dir, 'base'));
		});
	}

	/** The slot says what it is doing while it runs without the mutant, which may take as long as the run before it. */
	public function testTheRunWithoutTheMutantIsASignOfLife(): Void {
		TempDir.with(dir -> {
			final saved: Null<String> = Sys.getEnv(MutationSlot.PROGRESS_VAR);
			Sys.putEnv(MutationSlot.PROGRESS_VAR, dir.file('progress'));
			CliFixture.always(() -> Sys.putEnv(MutationSlot.PROGRESS_VAR, saved), () -> {
				Assert.equals('KILLED', track(dir, { red: [CHEAP] }));
			});
			Assert.equals('arms: F running without its cut', File.getContent(dir.file('schema/progress.base')));
		});
	}

	/**
	 * The verdict of the last of the tracks `names` (`F` alone when absent) run in a slot over the composed build, or each over a
	 * build of its `own`: `red` are the tests their mutant breaks, `redBase` the ones red without it, `expected` what they expect
	 * by name, `first` the fixture an earlier run of `F` ended at, and `marks` what the runner does besides: `spoil.<side>` leaves
	 * the tree of that side changed, `unreported` writes no fixture report.
	 */
	private static function track(
		dir: TempDir, facts: {
			red: Array<String>,
			?redBase: Array<String>,
			?expected: String,
			?first: String,
			?names: Array<String>,
			?marks: Array<String>,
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
			filter: 'unit.a.CheapTest,unit.b.CostlyTest',
			expected: facts.expected ?? '',
			killers: BOTH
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
	private static function runs(dir: TempDir, side: String): Array<Array<String>> {
		final log: String = dir.file('schema/runs.$side');
		return FileSystem.exists(log) ? [ for (line in File.getContent(log).trim().split('\n')) line.split(' ') ] : [];
	}

}
