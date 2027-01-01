package unit.dev;

import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JsonFormat;
import dev.ArmRegistry;
import dev.BaselineWriter;
import dev.GateTree;
import dev.MutantLedger;
import dev.MutantOperators;
import dev.MutantRecheck;
import dev.MutantsFirst;
import dev.MutationArm;
import dev.MutationAuto;
import dev.MutationSlot;
import dev.SliceGate;
import devkit.Cmd.cmd;
import devkit.Summary.Outcome;
import haxe.ds.Either;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;
import unit.dev.WorkflowStates.WorkflowState;

using Lambda;
using StringTools;

/**
 * A slice's own generated mutants ahead of its gate: the worker's step that runs them, the gate mode behind it, and the recheck
 * that runs again only what a change of the tests can move.
 */
@:access(unit.dev.MutationAutoTest) @:access(unit.dev.SliceGateTest) @:nullSafety(Strict) final class CheckStepMutantsTest extends Test {

	private static final WORKER: String = '.claude/workflows/slice-worker.yaml';
	private static final OLD: String = 'unit.OldTest';
	private static final NEW: String = 'unit.NewTest';

	/** Both edges into the gate pass the step, and only an answer it has for the worker keeps the gate from running. */
	public function testEveryWayToTheGatePassesTheMutantsFirst(): Void {
		WorkflowStates.with(WORKER, states -> {
			for (edge in ['gate_baseline', 'rebaseline'])
				Assert.equals('mutants_first', WorkflowStates.nextOf(WorkflowStates.named(states, edge), 0));
			final step: WorkflowState = WorkflowStates.named(states, 'mutants_first');
			Assert.equals('gate', WorkflowStates.nextOf(step, MutantsFirst.CLEAR));
			Assert.equals('mutants_open', WorkflowStates.nextOf(step, MutantsFirst.OPEN));
			Assert.equals('gate', WorkflowStates.nextOf(step, MutantsFirst.UNANSWERED));
			Assert.equals('gate', step.fields['on_timeout']);
			Assert.stringContains('slice-gate "$$tree" ${MutantsFirst.FLAG}', step.fields['command'] ?? '');
		});
	}

	/** The worker answers the list with a commit, outside the gate's own fix rounds, and the gate takes what is left at the end. */
	public function testTheOpenMutantsGoBackToTheWorkerAndTheLoopEndsInTheGate(): Void {
		WorkflowStates.with(WORKER, states -> {
			final open: WorkflowState = WorkflowStates.named(states, 'mutants_open');
			Assert.equals('commit', open.transitions['gate']);
			Assert.equals('check', open.transitions['check']);
			Assert.equals('gate', open.fields['on_exhausted']);
			Assert.isTrue(open.text.contains('{{stdout}}'), 'the prompt carries the list');
			final command: String = WorkflowStates.named(states, 'gate').fields['command'] ?? '';
			Assert.stringContains('slice-gate "$$tree" $$GATE_FLAGS', command, 'the gate runs every row');
		});
	}

	/** The step in the workflow engine: each exit of the command takes its route and its table reaches the next state. */
	public function testTheStepRunsTheCommandInTheTree(): Void {
		WorkflowExec.withEngine(root -> TempDir.with(dir -> {
			FileSystem.createDirectory(dir.file('tree/bin'));
			FileSystem.createDirectory(dir.file('tree/tools/src'));
			for (exit => next in [0 => 'gate', 1 => 'mutants_open', 2 => 'gate']) {
				File.saveContent(
					dir.file('tree/bin/dev.js'),
					'console.log(process.argv.slice(2).join(" ") + " engine=" + process.env.APQ_BIN);process.exitCode = $exit;\n'
				);
				final reply: String = anyparse.grammar.json.JValueWriter.write(WorkflowExec.run(root, WORKER, 'mutants_first', {
					cwd: dir.file('tree'),
					env: [],
					visits: [],
					context: []
				}));
				Assert.stringContains('"$next"', reply);
				Assert.stringContains('--mutants engine=', reply);
			}
		}));
	}

	/** What a change of the tests can move runs again: a survivor, a kill by a changed class alone, an error. The rest stands. */
	@:pin('control')
	@:killer('M-RECHECK-KEEPS-SURVIVOR', 'M-RECHECK-KEEPS-KILL', 'M-RECHECK-IGNORES-PINS', 'M-RECHECK-IGNORES-LEDGER')
	public function testOnlyWhatAChangedTestCanMoveRunsAgain(): Void {
		final mutants: Array<Mutant> = [ for (line in 1...9) mutant(line) ];
		final record: MutantRunRecord = recordOf([
			recorded(mutants[0], MutationAuto.SURVIVED, []),
			recorded(mutants[1], MutationAuto.KILLED, ['$OLD.testA']),
			recorded(mutants[2], MutationAuto.KILLED, ['$NEW.testA']),
			recorded(mutants[3], MutationSlot.HUNG, []),
			recorded(mutants[4], MutationAuto.EQUIVALENT, []),
			recorded(mutants[5], MutationAuto.NOT_COMPILED, []),
			recorded(mutants[6], MutationAuto.NOT_RUN, []),
			recorded(mutants[7], MutationAuto.NO_VERDICT, [])
		]);
		final free: String -> Bool = _ -> false;
		final touched: MutantRecheck = new MutantRecheck(record, [NEW]);
		Assert.same([2, 4, 5, 6, 7], linesOf(touched.standing(mutants, [], free)));
		final kill: AutoOutcome = touched.standing(mutants, [], free)[0];
		Assert.equals(MutationAuto.KILLED, kill.verdict);
		Assert.equals('a.Score.value', kill.member);
		Assert.same(['$OLD.testA'], kill.failedFixtures);
		final ledger: Array<MutantEntry> = [MutationAutoTest.acceptance('a.Score', 'value', 'IfExpr:1', 'return-default')];
		Assert.same([1, 2, 4, 5, 6, 7], linesOf(touched.standing(mutants, ledger, free)), 'an accepted survivor needs no run');
		Assert.same([], linesOf(touched.standing(mutants, [], member -> member == 'a.Score.value')), 'a pin needs its own proof');
		final untouched: MutantRecheck = new MutantRecheck(record, []);
		Assert.same([1, 2, 3, 4, 5, 6, 7], linesOf(untouched.standing(mutants, [], free)), 'no test changed: only an error runs');
		Assert.same([], linesOf(touched.standing([mutant(40)], [], free)), 'the record does not name it');
	}

	/** A survivor outlived every class it ran under, so only the changed ones can kill it; another verdict needs them all. */
	@:pin('control')
	@:killer('M-RECHECK-SURVIVOR-RUNS-ALL')
	public function testASurvivorRunsOnTheChangedClassesAlone(): Void {
		final mutants: Array<Mutant> = [ for (line in 1...5) mutant(line) ];
		final record: MutantRunRecord = recordOf([
			recorded(mutants[0], MutationAuto.SURVIVED, [], OLD),
			recorded(mutants[1], MutationAuto.KILLED, ['$NEW.testA'], '$OLD,$NEW'),
			recorded(mutants[2], MutationAuto.KILLED, ['$NEW.testA'], 'ALL'),
			recorded(mutants[3], MutationAuto.SURVIVED, [], '')
		]);
		final touched: MutantRecheck = new MutantRecheck(record, [NEW]);
		Assert.same(Track(NEW, ''), touched.placeOf(mutants[0]));
		Assert.same(Track('$OLD,$NEW', ''), touched.placeOf(mutants[1]));
		Assert.same(Track('ALL', ''), touched.placeOf(mutants[2]));
		Assert.same(Track(NEW, ''), touched.placeOf(mutants[3]), 'no test reached it before');
		final untouched: MutantRecheck = new MutantRecheck(record, []);
		Assert.same(Track(OLD, ''), untouched.placeOf(mutants[0]), 'a pinned one runs where it ran');
		Assert.same(Unreached, untouched.placeOf(mutants[3]));
		Assert.isTrue(untouched.placeOf(mutant(40)).match(Unrun(_)));
	}

	/** Anything but a test class, an arm or an acceptance can move a mutant no record answers for, and so does a class taken out. */
	@:pin('control')
	@:killer('M-RECHECK-TAKES-ANY-CHANGE', 'M-RECHECK-TAKES-A-GONE-CLASS')
	public function testAChangeOfMoreThanTestsAsksForAWholeRun(): Void {
		final arms: String = '${ArmRegistry.DIRECTORY}/a.json';
		final accepted: String = '${MutantLedger.DIRECTORY}/a.json';
		Assert.same([NEW], MutantRecheck.changedClasses([arms, 'test/unit/NewTest.hx', accepted], []));
		Assert.same([], MutantRecheck.changedClasses([], []));
		for (path in ['src/a/Score.hx', 'test/unit/Helper.hx', 'test/fixtures/a.json', 'docs/a.md'])
			Assert.isNull(MutantRecheck.changedClasses(['test/unit/NewTest.hx', path], []), path);
		Assert.isNull(MutantRecheck.changedClasses(['test/unit/NewTest.hx'], ['test/unit/NewTest.hx']));
	}

	/**
	 * A survivor is run again after its test was tightened, with no reach recording, and the record keeps the whole run it stands on;
	 * an acceptance closes one with no build at all; a change of the code runs every mutant again.
	 */
	@:pin('control')
	@:killer('M-AUTO-RECHECK-NEVER', 'M-AUTO-RECORD-FORGETS-ITS-COMMIT', 'M-AUTO-RECHECK-RUNS-ALL')
	public function testARunAfterATestChangeTakesOnlyTheOpenMutants(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, base, slot) -> {
			final file: String = dir.file('mutants-run.json');
			final kept: RecordOptions = { file: file, recheck: true };
			final run: (String, Int) -> String = (range, status) ->
				CliFixture.captureStdout(() -> Assert.equals(status, MutationAuto.run(repo, range, '1', false, slot, null, kept)));
			final test: String = Path.join([repo, 'test/autoexample/ScoreTest.hx']);
			final loose: String = File.getContent(test);
			// a run given no engine reads the tree's own, and with it the pins of the tree
			Sys.putEnv('APQ_BIN', null);
			Sys.putEnv('APQ_AUTO_FIXTURE_LOOSE', '1');
			final whole: String = MutationAutoTest.fixtureRange(repo, base);
			final wholeTip: String = whole.split('..')[1];
			Assert.isFalse(run(whole, 1).contains('rechecked:'), 'nothing is recorded yet');
			final first: Null<MutantRunRecord> = MutantRecheck.read(file);
			Assert.equals(wholeTip, first?.tip);
			Assert.equals(1, first?.open.length);
			Assert.equals('autoexample.ScoreTest', first?.mutants[0].filter);
			final site: String = first?.mutants[0].site ?? '';
			final mutator: String = first?.mutants[0].mutator ?? '';
			Assert.stringContains(site, first?.open[0] ?? '');

			File.saveContent(test, loose.replace("== '1' ? 0 : 2", "== '1' ? 2 : 2"));
			final tightened: String = run('$base..${committed(repo, 'tighten the test')}', 0);
			Assert.stringContains('rechecked: 1 mutant(s), 0 verdict(s) of $wholeTip stand', tightened);
			Assert.stringContains('1 killed (0 hung), 0 survived', tightened);
			Assert.isFalse(tightened.contains('reach '), tightened);
			final second: Null<MutantRunRecord> = MutantRecheck.read(file);
			Assert.equals(wholeTip, second?.tip, 'the verdicts are still those of the whole run');
			Assert.equals(MutationAuto.SURVIVED, second?.mutants[0].verdict);
			Assert.equals(head(repo), second?.lastTip);
			Assert.same([], second?.open);

			File.saveContent(test, loose);
			final loosened: String = '$base..${committed(repo, 'loosen it again')}';
			final argv: Array<String> = ['--auto', loosened, '--jobs', '1', '--repo', repo, '--record', file, '--recheck'];
			final back: String = CliFixture.captureStdout(() -> Assert.equals(1, MutationArm.main(argv)));
			Assert.stringContains('rechecked: 0 mutant(s), 1 verdict(s)', back);
			Assert.isTrue(MutantLedger.accept(repo, site, mutator, 'the fixture of this test takes any score').match(Right(_)));
			final closed: String = run('$base..${committed(repo, 'accept the survivor')}', 0);
			Assert.stringContains('1 accepted', closed);
			Assert.isFalse(closed.contains('build '), closed);

			final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
			File.saveContent(score, File.getContent(score).replace('return 2;', 'return 3;'));
			committed(repo, 'change the code'); // noqa: unused-return-value
			Assert.isFalse(run(MutationAutoTest.fixtureRange(repo, base), 0).contains('rechecked:'), 'the code changed');
			Assert.equals(head(repo), MutantRecheck.read(file)?.tip);
			final gated: RecordOptions = { file: file, recheck: false };
			final again: String = CliFixture.captureStdout(
				() -> Assert.equals(0, MutationAuto.run(repo, MutationAutoTest.fixtureRange(repo, base), '1', false, slot, null, gated))
			);
			Assert.isFalse(again.contains('rechecked:'), 'the gate asks for a whole run though the record would answer');
		}));
	}

	/** The mode answers what its row left: the open mutants of this commit, or that nothing was read, which is the gate's to say. */
	@:pin('control')
	@:killer('M-MUTANTS-FIRST-STALE-RECORD', 'M-MUTANTS-FIRST-BUILDS-FOR-NONE')
	public function testTheModeListsTheOpenMutantsOfThisCommitOnly(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, base, _) -> {
			final logs: String = dir.file('logs');
			FileSystem.createDirectory(logs);
			var rows: Int = 0;
			final answer: (String, Outcome, Null<String>, Int) -> String = (from, outcome, lastTip, status) -> {
				final gate: GateTree = new GateTree(optionsOf(repo, logs, from));
				final ran: String = lastTip ?? '';
				if (ran != '') MutantRecheck.save(Path.join([logs, MutantRecheck.FILE]), {
					base: from,
					tip: ran,
					mutants: [],
					lastTip: ran,
					open: ['SURVIVED the row']
				});
				CliFixture.captureStdout(() -> Assert.equals(
					status, MutantsFirst.run(gate, () -> {
						rows++;
						gate.summary.time(SliceGate.AUTO_ROW, () -> outcome);
					})
				));
			};
			final tip: String = head(repo);
			final none: String = answer(tip, Passed, null, MutantsFirst.CLEAR);
			Assert.stringContains('the change makes none', none);
			Assert.equals(0, rows, 'no mutant asks for no build');
			final engine: String = Path.join([repo, 'bin/apq']);
			final launcher: String = File.getContent(engine);
			File.saveContent(engine, 'exit 1\n');
			Assert.stringContains('no plan', answer(base, Passed, null, MutantsFirst.UNANSWERED));
			File.saveContent(engine, launcher);
			Assert.equals(0, rows);
			answer(base, Failed('crashed'), null, MutantsFirst.UNANSWERED); // noqa: unused-return-value
			final stale: String = answer(base, Failed('crashed'), base, MutantsFirst.UNANSWERED);
			Assert.isFalse(stale.contains('SURVIVED the row'), stale);
			final open: String = answer(base, Failed('a survivor'), tip, MutantsFirst.OPEN);
			Assert.stringContains('open: 1 (', open);
			Assert.stringContains('SURVIVED the row', open);
			Assert.stringContains('mutation-auto', open);
			Assert.isFalse(answer(base, Passed, tip, MutantsFirst.CLEAR).contains('SURVIVED the row'));
			Assert.equals(4, rows);
		}));
	}

	/** `dev slice-gate <tree> --mutants` builds and starts the `mutation-auto` branch, told what it is, and no other row. */
	@:pin('control')
	@:killer('M-GATE-MUTANTS-ON-A-RED-BUILD', 'M-GATE-MUTANTS-FLAG-DROPPED')
	public function testTheFlagRunsTheBuildAndTheOneRow(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, base, _) -> {
			final logs: String = dir.file('logs');
			FileSystem.createDirectory(logs);
			FileSystem.createDirectory(Path.join([repo, 'tools']));
			for (hxml in ['tools/dev.hxml', 'bin/apq-js.hxml', 'test-js.hxml']) File.saveContent(Path.join([repo, hxml]), '');
			File.saveContent(
				Path.join([logs, GateTree.BASELINE_FILE]),
				BaselineWriter.write({
					base: base,
					lists: JObject([]),
					infra: [],
					frozen: []
				}, JsonFormat.instance.compactWriteOptions)
			);
			final branches: String = Path.join([logs, 'branches.log']);
			final told: String = Path.join([logs, 'rows/told']);
			File.saveContent(
				dir.file('self.js'),
				'require("fs").appendFileSync(__dirname + "/told", process.argv.join(" "));\n${SliceGateTest.FAKE_SELF}'
			);
			final haxes: String = dir.file('haxes');
			FileSystem.createDirectory(haxes);
			final compiler: Int -> Void = code -> {
				File.saveContent('$haxes/haxe', '#!/bin/sh\nexit $code\n');
				js.node.Fs.chmodSync('$haxes/haxe', '755');
			};
			final path: String = Sys.getEnv('PATH') ?? '';
			CliFixture.withEnvironment([
				'PATH' => '$haxes:$path',
				'WF_THREADS' => '2',
				SliceGate.SELF_VAR => dir.file('self.js')
			], () -> {
				final run: Int -> String = status ->
					CliFixture.captureStdout(() -> Assert.equals(status, SliceGate.main([repo, '--mutants', '--logs', logs])));
				compiler(1);
				Assert.stringContains('build', run(MutantsFirst.UNANSWERED));
				Assert.isFalse(FileSystem.exists(branches), 'a red build starts no row');
				compiler(0);
				final table: String = run(MutantsFirst.CLEAR);
				Assert.equals('mutation-auto\n', File.getContent(branches));
				Assert.stringContains('--mutants', File.getContent(told));
				Assert.isFalse(table.contains('suite'), table);
				Assert.isFalse(FileSystem.exists(Path.join([logs, SliceGate.TABLE_FILE])), 'the table of a gate is not its');
			});
		}));
	}

	/** The record answers for the base, the mutants and the commits it can compare; asked anything else it asks for a whole run. */
	@:pin('control')
	@:killer('M-RECHECK-ANY-BASE')
	public function testTheRecordAnswersOnlyForItsOwnRange(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, base, _) -> {
			final file: String = dir.file('mutants-run.json');
			final tip: String = head(repo);
			final plan: MutantPlan = switch MutantOperators.planOf(repo, repo, base, tip) {
				case Left(why): throw why;
				case Right(made): made;
			}
			final mutants: Array<Mutant> = plan.mutants;
			final asks: (String, String, Array<Mutant>) -> Bool = (from, to, made) ->
				MutantRecheck.since(repo, from, to, file, made) == null;
			Assert.isTrue(asks(base, tip, mutants), 'there is no record');
			File.saveContent(file, '{');
			Assert.isTrue(asks(base, tip, mutants), 'the record does not read');
			MutantRecheck.save(file, {
				base: base,
				tip: tip,
				mutants: mutants.map(made -> recorded(made, MutationAuto.SURVIVED, [])),
				lastTip: tip,
				open: []
			});
			Assert.isFalse(asks(base, tip, mutants));
			Assert.isTrue(asks(tip, tip, mutants), 'another base');
			Assert.isTrue(asks(base, 'no-such-commit', mutants));
			Assert.isTrue(asks(base, tip, []), 'fewer mutants');
			Assert.isTrue(asks(base, tip, mutants.map(_ -> mutant(40))), 'other mutants');
			FileSystem.deleteFile(Path.join([repo, 'test/autoexample/ScoreTest.hx']));
			Assert.isTrue(asks(base, committed(repo, 'drop the test'), mutants), 'a test class is gone');
		}));
	}

	private static function mutant(line: Int): Mutant {
		return MutationAutoTest.outcome('a.Score.value', 'return-default', line, MutationAuto.KILLED).mutant;
	}

	private static function recorded(mutant: Mutant, verdict: String, fixtures: Array<String>, filter: String = ''): RecordedMutant {
		final end: AutoOutcome = {
			member: 'a.Score.value',
			mutant: mutant,
			verdict: verdict,
			detail: '',
			failedFixtures: fixtures
		};
		return MutantRecheck.recorded(end, filter == '' ? Unreached : Track(filter, ''));
	}

	private static function recordOf(mutants: Array<RecordedMutant>): MutantRunRecord {
		return {
			base: 'base',
			tip: 'tip',
			mutants: mutants,
			lastTip: 'tip',
			open: []
		};
	}

	private static function linesOf(ends: Array<AutoOutcome>): Array<Int> {
		return ends.map(end -> end.mutant.line);
	}

	private static function optionsOf(tree: String, logs: String, base: String): GateOptions {
		return {
			tree: tree,
			logs: logs,
			baseline: false,
			base: base,
			frozen: [],
			infra: [],
			arms: [],
			allow: [],
			allowArms: [],
			noArms: true,
			threads: null,
			run: 'r'
		};
	}

	private static function committed(repo: String, message: String): String {
		LiveGitTree.commit(repo, message);
		return head(repo);
	}

	private static function head(repo: String): String {
		return cmd('git -C $repo rev-parse HEAD').check().out.trim();
	}

}
