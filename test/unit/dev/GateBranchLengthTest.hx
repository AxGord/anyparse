package unit.dev;

import dev.BranchWatch;
import devkit.Branches;
import devkit.Command;
import devkit.Summary;
import haxe.io.Path;
import sys.io.File;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/** A gate branch is cut for its silence and never for its length, and the row it stood in says so. */
@:nullSafety(Strict) final class GateBranchLengthTest extends Test {

	/** The run the stand-in branches report for. */
	private static inline final RUN: String = 'r1';

	/** The silence limit of a stand-in branch, in milliseconds. */
	private static inline final IDLE_MS: Int = 2000;

	/** What an hour's timer takes here, in milliseconds: a limit of two hours ends well before a `moving` branch does. */
	private static inline final HOUR_MS: Int = 200;

	/**
	 * A stand-in branch `<mode> <report> <first> <whole>`: `silent` leaves the report `first` and stands in its second row, `moving`
	 * starts a test every few milliseconds past the silence limit and then leaves `whole`, `unstarted` never starts a row.
	 */
	private static final WORKER: String = [
		'const fs=require("fs");const [mode,report,first,whole]=process.argv.slice(2);',
		'const say=text=>fs.writeFileSync(report+".progress",text);',
		'setTimeout(()=>process.exit(3),12000);',
		'if(mode!=="unstarted"){fs.writeFileSync(report,first);say("corpus: unit.Fake."+"t".repeat(150));}',
		'let n=0;if(mode==="moving"){setInterval(()=>say("corpus: unit.Fake.test"+ ++n),40);',
		'setTimeout(()=>{fs.writeFileSync(report,whole);process.exit(0)},3000);}'
	].join('');

	/** Two hours are no limit for a branch whose suite keeps starting tests. */
	@:pin('control')
	@:killer('M-GATE-BRANCH-WALL-CAP')
	public function testABranchThatKeepsMovingIsNotCutByItsLength(): Void {
		final summary: Summary = ran([['suite', 'corpus']], _ -> 'moving');
		Assert.same([Passed, Passed], summary.steps().map(step -> step.outcome));
	}

	/** A silent branch is cut: its ended row keeps its result, the other names the limit and the whole step it stood at. */
	@:pin('control')
	@:killer('M-GATE-BRANCH-AWAITS-FIRST-ROW', 'M-BRANCHES-CUT-LOSES-ITS-LIMIT', 'M-BRANCHES-KEEPS-OLD-PROGRESS')
	public function testASilentBranchNamesTheLimitAndWhatRan(): Void {
		final summary: Summary = ran([['suite', 'corpus'], ['jvm']], rows -> rows[0] == 'jvm' ? 'unstarted' : 'silent');
		Assert.same(Passed, outcomeOf(summary, 'suite'));
		final stood: String = whyOf(summary, 'corpus');
		Assert.stringContains('made no progress for 2 s — last started: corpus: unit.Fake.ttt', stood);
		final unstarted: String = whyOf(summary, 'jvm');
		Assert.stringContains('made no progress for 2 s', unstarted);
		Assert.isFalse(unstarted.contains('last started'), 'the row of an earlier run is quoted: $unstarted');
	}

	/** Run stand-in `branches`, each in its `mode`, where an earlier run left a progress file for every one. */
	private static function ran(branches: Array<Array<String>>, mode: Array<String> -> String): Summary {
		final summary: Summary = new Summary();
		TempDir.with(dir -> {
			final report: Array<String> -> String = rows -> Path.join([dir.path, '${rows[0]}.json']);
			final worker: String = dir.file('worker.js');
			File.saveContent(worker, WORKER);
			for (rows in branches) File.saveContent(Branches.progressFile(report(rows)), 'an earlier run');
			final passed: Array<String> -> String = rows -> {
				final done: Summary = new Summary();
				for (name in rows) done.add(name, Passed);
				Branches.encode(RUN, done.steps(), []);
			};
			final command: Array<String> -> Command = rows ->
				BranchWatch.watchBranch(
					Command.of(['node', worker, mode(rows), report(rows), passed([rows[0]]), passed(rows)]), rows,
					Branches.progressFile(report(rows))
				);
			CliFixture.withEnvironment(
				[BranchWatch.IDLE_VAR => '$IDLE_MS'],
				() -> FastHours.with(HOUR_MS, () -> Branches.run(RUN, branches, branches.flatten(), command, report, summary))
			);
		});
		return summary;
	}

	private static function outcomeOf(summary: Summary, name: String): Null<Outcome> {
		return summary.steps().find(step -> step.name == name)?.outcome;
	}

	/** Why the row `name` did not run. */
	private static function whyOf(summary: Summary, name: String): String {
		return switch outcomeOf(summary, name) {
			case NotRun(why): why;
			case other: '$other';
		};
	}

}
