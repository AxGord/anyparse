package unit.dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.IndexScope;
import anyparse.query.ParseGate;
import anyparse.query.QueryNode;
import anyparse.query.SymbolIndex;
import dev.MutantOperators;
import dev.MutantRecheck;
import dev.MutationAuto;
import dev.MutationBase;
import dev.MutationLease;
import dev.MutationReach;
import dev.MutationResume;
import dev.MutationSlot;
import dev.SliceGate;
import devkit.Cmd.cmd;
import devkit.Lease.LeaseMode;
import devkit.TmpLifecycle;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using Lambda;
using StringTools;

/**
 * `dev.MutationBase`: a generated mutant that survives at the tip is run on the base too, by the code it changes, with the
 * base's own tests. The gap the base had is reported and passes; a check the range lost, code the base did not hold and a
 * base that gives no verdict stay red, each with its reason.
 */
@:access(unit.dev.MutationAutoTest)
@:access(unit.dev.MutationReachRunTest)
@:access(dev.MutationAuto)
@:access(dev.MutationBase)
@:nullSafety(Strict) final class MutationAutoOldSurvivorTest extends Test {

	private static final TYPE: String = 'pkg.A';
	private static final FILE: String = 'src/pkg/A.hx';

	/** The footer of a whole and green reach recording. */
	private static final WHOLE: String = '# fixture reach recording complete\n';

	private static final REACH_HEAD: String = 'reach\tautoexample.Score.';

	/** The fixture's tests, `testLost` the one that checks `Score.lost`. */
	private static final TESTS: Array<String> = [
		'  public function testValue() utest.Assert.equals(2, Score.value());',
		'  public function testOld() utest.Assert.isTrue(Score.old(5) > 0);'
	];

	private static final LOST_TEST: String =
		'  public function testLost() {\n    utest.Assert.equals(5, Score.lost(5));\n    utest.Assert.equals(1, Score.lost(2));\n  }';

	/**
	 * One range with a survivor of each end: a gap the base has, a check the range removed with its test, changed code and a new member.
	 * The base runs its own tests, so the removed one still speaks there though the tip's map knows nothing of it.
	 */
	@:pin('control')
	@:killer('M-BASE-GAP-STAYS-RED', 'M-BASE-RUNS-THE-TIP', 'M-BASE-KEPT-REACH-UNREAD', 'M-BASE-OPEN-UNSETTLED')
	public function testEachSurvivorIsSettledByTheSameMutationOnTheBaseUnderTheTestsOfTheBase(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, _, slot) -> {
			final store: String = dir.file('verdicts');
			final base: String = committed(repo, [gated(
				'old', 'sum = a'
			), gated('lost', 'sum = a')], TESTS.concat([LOST_TEST]), 'the base');
			baseReach(repo, store, base, ['old\tautoexample.ScoreTest\ttestOld', 'lost\tautoexample.ScoreTest\ttestLost']);
			final changed: Array<String> = ['fresh', 'old', 'lost'].map(name -> gated(name, 'sum = a + 0'));
			final tip: String = committed(repo, changed, TESTS, 'the tip');
			tipReach(repo, base, tip, [
				'${REACH_HEAD}old\tautoexample.ScoreTest\ttestOld',
				'unreached\tautoexample.Score.lost',
				'unreached\tautoexample.Score.fresh'
			]);
			final out: String = ran(repo, base, tip, slot, store, 1);

			for (mutator in ['condition-false', 'condition-true', 'boundary-flip'])
				Assert.isTrue(rowOf(out, 'old', mutator).contains('OLD-SURVIVOR'), out);
			Assert.stringContains('the base has the same gap, at its line 6', rowOf(out, 'old', 'condition-false'));
			for (mutator in ['condition-false', 'condition-true']) {
				final row: String = rowOf(out, 'lost', mutator);
				Assert.isTrue(row.trim().startsWith('SURVIVED'), row);
				Assert.stringContains('no test reaches its member; LOST CHECK, the base kills it: 1 tests failed', row);
				Assert.stringContains('testLost', row);
			}
			Assert.isTrue(rowOf(out, 'lost', 'boundary-flip').contains('OLD-SURVIVOR'), 'no test of the base meets the boundary');
			Assert.stringContains(
				'no counterpart on the base: the code it changes is new or changed', rowOf(out, 'old', 'delete-statement')
			);
			Assert.isTrue(rowOf(out, 'old', 'delete-statement').trim().startsWith('SURVIVED'));
			for (mutator in [
				'condition-false',
				'condition-true',
				'boundary-flip',
				'delete-statement',
				'return-default'
			])
				Assert.stringContains(
					'no counterpart on the base: its member is not there as a method: declared 0 times', rowOf(out, 'fresh', mutator)
				);
			Assert.stringContains(', 4 old survivor(s) the base has too', rowOf(out, 'total:', ''));
			for (phase in ['base plan', 'base render', 'base build', 'base runs']) Assert.stringContains(', $phase ', out);
			Assert.equals(-1, out.indexOf('base reach'), 'the kept recording of the base answers');
			Assert.stringContains('base run: 16 survivor(s) of 3 member(s), looked up on $base', out);
			final trees: String = cmd('git worktree list --porcelain').at(repo).check().out;
			Assert.equals(2, trees.split('worktree ').length, 'no checkout of either commit is left: $trees');

			// nothing of these members can be mutated on the base, so nothing is built there
			final old: String = gated('old', 'sum = a');
			final empty: String = '  public static function bare(a: Int): Void {}';
			final before: String = committed(repo, [old, empty], TESTS, 'an empty member');
			final after: String = committed(repo, [old, gated('bare', 'sum = a')], TESTS, 'fill it');
			tipReach(repo, before, after, ['unreached\tautoexample.Score.bare']);
			final planned: String = ran(repo, before, after, slot, store, 1);
			Assert.stringContains('no counterpart on the base: its member has no mutant there', rowOf(planned, 'bare', 'condition-false'));
			Assert.stringContains(', base plan ', planned);
			Assert.equals(-1, planned.indexOf('base render'), planned);

			FileSystem.deleteFile(Path.join([repo, 'bin/apq']));
			Assert.equals('', ran(repo, before, after, slot, store, 2), 'a range whose change cannot be read is refused');
		}));
	}

	/**
	 * A member the range only laid out anew passes with every gap it had; an amended tip reads the base's verdicts back and records
	 * nothing of the base again. A base that does not build settles nothing.
	 */
	@:pin('control')
	@:killer('M-BASE-VERDICTS-UNKEPT', 'M-BASE-REFUSAL-PASSES', 'M-AUTO-OLD-SURVIVOR-FAILS', 'M-AUTO-RECORDS-SETTLED')
	public function testARangeWithTheGapsOfItsBasePassesAndABaseThatDoesNotBuildSettlesNothing(): Void {
		TempDir.with(dir -> MutationAutoTest.withEngineTree(dir, (repo, _, slot) -> {
			final store: String = dir.file('verdicts');
			final reached: Array<String> = ['${REACH_HEAD}old\tautoexample.ScoreTest\ttestOld'];
			final base: String = committed(repo, [gated('old', 'sum = a')], TESTS, 'the base');
			baseReach(repo, store, base, ['old\tautoexample.ScoreTest\ttestOld']);
			final tip: String = committed(repo, [gated('old', 'sum = a', ' // once')], TESTS, 'lay it out');
			tipReach(repo, base, tip, reached);
			final record: String = dir.file('mutants-run.json');
			final first: String = ran(repo, base, tip, slot, store, 0, { file: record, recheck: false });
			Assert.stringContains('0 survived, ', rowOf(first, 'total:', ''));
			Assert.stringContains(', 5 old survivor(s) the base has too', rowOf(first, 'total:', ''));
			final kept: Null<MutantRunRecord> = MutantRecheck.read(record);
			Assert.same(
				[ for (_ in 0...5) MutationAuto.SURVIVED ], kept?.mutants.map(mutant -> mutant.verdict), 'the ends of the tip alone'
			);
			Assert.same([], kept?.open);

			// a recheck after a change of the tests alone settles by the base as the whole run did
			final more: Array<String> = TESTS.concat(['  public function testMore() utest.Assert.pass();']);
			final tested: String = committed(repo, [gated('old', 'sum = a', ' // once')], more, 'test it');
			final again: String = ran(repo, base, tested, slot, store, 0, { file: record, recheck: true });
			Assert.stringContains('rechecked: 5 mutant(s), 0 verdict(s) of $tip stand', again);
			Assert.stringContains(', 5 old survivor(s) the base has too', rowOf(again, 'total:', ''));

			final amended: String = committed(repo, [gated('old', 'sum = a', ' // twice')], TESTS, 'amend it');
			tipReach(repo, base, amended, reached);
			final second: String = ran(repo, base, amended, slot, store, 0);
			Assert.stringContains('resumed: 5 verdict(s)', second);
			Assert.stringContains(', 5 old survivor(s) the base has too', rowOf(second, 'total:', ''));


			final common: String = Path.join([repo, 'test-js-common.hxml']);
			final sound: String = File.getContent(common);
			File.saveContent(common, '-main MissingFixture\n');
			final broken: String = committed(repo, [gated('old', 'sum = a')], TESTS, 'break the build');
			baseReach(repo, store, broken, ['old\tautoexample.ScoreTest\ttestOld']);
			File.saveContent(common, sound);
			final mended: String = committed(repo, [gated('old', 'sum = a', ' // thrice')], TESTS, 'mend it');
			tipReach(repo, broken, mended, reached);
			final third: String = ran(repo, broken, mended, slot, store, 1);
			Assert.stringContains('no verdict of the base: the composed build failed', rowOf(third, 'old', 'condition-false'));
			Assert.stringContains(' 5 survived, ', rowOf(third, 'total:', ''));
			final storeless: String = ran(repo, broken, mended, slot, '', 1);
			Assert.stringContains('no verdict of the base: its reach was not recorded', rowOf(storeless, 'old', 'condition-false'));

			// a recording of the base that was cut is read again, and never believed
			final cut: String = dir.file('cut');
			final maps: String = Path.join([cut, 'base/reach', treeOf(repo, base)]);
			FileSystem.createDirectory(maps);
			File.saveContent(
				Path.join([maps, '$tip.tsv']),
				'# mutation reach of tree ${treeOf(repo, base)} against $tip\n${REACH_HEAD}old\tautoexample.ScoreTest\ttestOld\n'
			);
			final partial: String = ran(repo, base, tip, slot, cut, 1);
			Assert.stringContains(
				'no verdict of the base: NOT-RUN there, the reach map does not name its member', rowOf(partial, 'old', 'condition-false')
			);
			Assert.stringContains(', base reach ', partial);
		}));
	}

	/** The same mutation is found by its member's code: where it stands and how it is laid out say nothing, what it changes does. */
	@:pin('control')
	@:killer('M-BASE-CHANGED-CODE-PAIRED', 'M-BASE-OPERATOR-IGNORED')
	public function testACounterpartIsTheSameOperatorOnTheSameCodeWhereverItStands(): Void {
		final base: Array<Mutant> = mutants(['if (a > 3) b();', 'return a;']);
		final tip: Array<Mutant> = mutants(['c();', 'if (', 'a', '> 3) {', 'b();', 'c();', '}', 'return a + 1;']);
		final paired: String -> Array<Int> = mutator -> counterpartLines(tip, base, mutator);
		Assert.same([5], paired(MutantOperators.CONDITION_FALSE));
		Assert.same([5], paired(MutantOperators.CONDITION_TRUE));
		Assert.same([5], paired(MutantOperators.BOUNDARY_FLIP));
		Assert.same([], paired(MutantOperators.RETURN_DEFAULT), 'another value is returned');
		Assert.same([], counterpartLines(mutants(['if (a > 4) b();', 'return a;']), base, MutantOperators.CONDITION_FALSE));
		// each operand of one condition is dropped by an operator of its own
		final both: Array<Mutant> = mutants(['if (a > 3 && a < 9) b();', 'return a;']);
		Assert.same([5], counterpartLines(both, both, MutantOperators.DROP_LEFT));
		Assert.same([5], counterpartLines(both, both, MutantOperators.DROP_RIGHT));
		// the value a return is replaced by is part of the mutation
		final other: Array<Mutant> = mutants(['return a;'], 'Null<Int>');
		Assert.same([], counterpartLines(other, base, MutantOperators.RETURN_DEFAULT));
	}

	/** Code a member holds several times is told apart by what is around it, and a copy more than the base had is never excused. */
	@:pin('control')
	@:killer('M-BASE-AROUND-UNREAD', 'M-BASE-NEW-COPY-EXCUSED')
	public function testCopiesOfOneCodeAreToldApartByWhatIsAroundThem(): Void {
		final base: Array<Mutant> = mutants(['if (a > 3) { if (a > 1) b(); }', 'if (a > 5) { if (a > 1) c(); }', 'return a;']);
		final inner: Array<Mutant> -> Int -> Array<Int> = (tip, line) ->
			[
				for (m in tip)
					if (m.line == line && m.mutator == MutantOperators.CONDITION_FALSE && m.find.contains('1'))
						for (found in MutationBase.counterparts(m, tip, base)) found.line
			];
		final moved: Array<Mutant> = mutants([
			'if (a > 5) {',
			'if (a > 1) c();',
			'}',
			'if (a > 3) {',
			'if (a > 1) b();',
			'}',
			'return a;'
		]);
		Assert.same([6], inner(moved, 6), 'the one before c()');
		Assert.same([5], inner(moved, 9), 'the one before b()');
		// neither copy has anything of the base around it, and there are as many as there were
		final relaid: Array<Mutant> = mutants(['while (a > 7)', 'if (a > 1) d();', 'if (a > 1) e();', 'return a;']);
		Assert.same([5, 6], inner(relaid, 6));
		final more: Array<Mutant> = mutants(['if (a > 1) d();', 'if (a > 1) e();', 'if (a > 1) f();', 'return a;']);
		Assert.same([], inner(more, 5), 'one of the three is new');
		final kept: Array<Mutant> = mutants([
			'if (a > 1) d();',
			'if (a > 3) { if (a > 1) b(); }',
			'if (a > 5) { if (a > 1) c(); }',
			'return a;'
		]);
		Assert.same([], inner(kept, 5), 'the new one is not excused by the two that stayed');
		Assert.same([5], inner(kept, 6), 'and does not hide them');
		Assert.same([6], inner(mutants(['if (a > 5) { if (a > 1) c(); }', 'return a;']), 5), 'the copy that went speaks for no other');
	}

	/** An argument's own text does not say what it is handed to, nor an initializer's what it is the value of. */
	@:pin('control')
	@:killer('M-MUTANT-CODE-ARGUMENT-ALONE')
	public function testAnAbsentArgumentIsTheSameMutationOnlyInTheSameCall(): Void {
		final base: Array<Mutant> = mutants(['B.take(a, a);', 'return a;']);
		final paired: Array<String> -> Int = lines -> counterpartLines(mutants(lines), base, MutantOperators.ARGUMENT_NULL).length;
		Assert.equals(2, paired(['c();', 'B.take(a, a);', 'return a;']));
		Assert.equals(0, paired(['B.give(a, a);', 'return a;']));
	}

	/** Every copy has to survive on a base whose run was clean; the first that does not decides the answer. */
	@:pin('control')
	@:killer('M-BASE-KILL-READ-AS-GAP', 'M-BASE-ONE-COPY-SPEAKS', 'M-BASE-RED-ANYWAY-IGNORED', 'M-BASE-NO-VERDICT-GAP',
		'M-BASE-BROKEN-TEST-VETOES')
	public function testOnlyACleanSurvivalOfEveryCopyMakesAGapOfTheBase(): Void {
		final end: (Int, String, ?Array<String>) -> AutoOutcome = (line, verdict, ?red) -> {
			final made: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-false', line, verdict, 'why');
			{
				member: made.member,
				mutant: made.mutant,
				verdict: verdict,
				detail: made.detail,
				failedFixtures: red
			};
		};
		final answerOf: Array<AutoOutcome> -> BaseAnswer = MutationBase.answerOf.bind(_, ['t.T.testBroken']);
		final alive: AutoOutcome = end(4, MutationAuto.SURVIVED);
		// a test red in the recording of the base as well checks nothing there, mutant or not
		Assert.same(Gap(4), answerOf([end(4, MutationAuto.SURVIVED, ['t.T.testBroken'])]));
		Assert.same(
			Silent('no verdict of the base: red there without the mutant too: t.T.testA'),
			answerOf([end(4, MutationAuto.SURVIVED, ['t.T.testBroken', 't.T.testA'])])
		);
		Assert.same(Caught('why'), answerOf([end(4, MutationAuto.KILLED, ['t.T.testBroken', 't.T.testA'])]));
		Assert.same(Gap(4), answerOf([alive, end(6, MutationAuto.SURVIVED, [])]));
		Assert.same(Caught('why'), answerOf([alive, end(6, MutationAuto.KILLED, ['t.T.testA'])]));
		for (verdict in [
			MutationAuto.NOT_COMPILED,
			MutationSlot.HUNG,
			MutationAuto.NO_VERDICT,
			MutationAuto.NOT_RUN,
			MutationAuto.EQUIVALENT
		]) Assert.same(Silent('no verdict of the base: $verdict there, why'), answerOf([end(4, verdict)]));
		Assert.same(
			Silent('no verdict of the base: red there without the mutant too: t.T.testA, t.T.testB'),
			answerOf([end(4, MutationAuto.SURVIVED, ['t.T.testA', 't.T.testB'])])
		);
		Assert.same(Silent('the base run gave its counterpart no end'), answerOf([]));
		final bare: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-false', 4, MutationAuto.NO_VERDICT);
		Assert.same(Silent('no verdict of the base: NO-VERDICT there'), answerOf([bare]));
		Assert.equals('the base has the same gap, at its line 4', MutationBase.settled(bare, Gap(4)).detail);
	}

	/**
	 * A recording cut short may miss a test that reaches the member and counts for nothing; one red in named tests has them run for
	 * every member, for they may have stopped before it. A member the recording left out is run by no test for it.
	 */
	@:pin('control')
	@:killer('M-BASE-CUT-RECORDING-COUNTS', 'M-BASE-UNMAPPED-RUNS', 'M-BASE-RED-TESTS-FORGOTTEN', 'M-BASE-LOAD-NARROWED',
		'M-BASE-UNSTEADY-READ-AS-BROKEN')
	public function testOnlyAWholeRecordingOfTheBaseNamesItsTests(): Void {
		final plan: ReachPlan = {
			targets: [ for (i => name in ['f', 'g', 'h', 'k']) {
				id: i + 1,
				member: 'p.A.$name',
				file: 'src/p/A.hx',
				select: 'FnMember:$name'
			} ],
			unmapped: []
		};
		final placements: String = [ for (id in 1...5) '$id\tok\tsrc/p/A.hx\n' ].join('');
		final hits: Array<String> = ['1\tp.T.testA', '2\tp.T.testB', '4\t(load)', '4\tp.T.testC'];
		final text: (Bool, Bool, Array<String>) -> String = (finished, clean, red) ->
			MutationReach.record(plan, placements, [2], hits, finished, clean, red).join('\n') + '\n';
		final recorded: (Bool, Bool, Array<String>) -> Map<String, MemberReach> = (finished, clean, red) ->
			MutationBase.recordedReach([text(finished, clean, red)]).members;
		Assert.equals(0, recorded(false, false, []).count());
		Assert.equals(0, recorded(false, true, ['p.U.testD']).count(), 'a cut recording names no whole of the red');
		Assert.equals(0, recorded(true, false, []).count(), 'red for a reason no test carries');

		final green: Map<String, MemberReach> = recorded(true, true, []);
		Assert.same(Track('p.T', 'p.T.testA'), MutationAuto.placeOf(green['p.A.f']));
		Assert.same(Unreached, MutationAuto.placeOf(green['p.A.h']));
		Assert.same(Unrun(MutationReach.COMPILE_TIME), MutationAuto.placeOf(green['p.A.g']));
		Assert.same([], green['p.A.g']?.tests);
		Assert.same(Track('ALL', 'p.T.testC'), MutationAuto.placeOf(green['p.A.k']), 'what runs at load is before every test');

		final red: Map<String, MemberReach> = recorded(true, false, ['p.T.testA', 'q.U.testD', 'q.U.testE']);
		Assert.same(Track('p.T,q.U', 'p.T.testA'), MutationAuto.placeOf(red['p.A.f']));
		Assert.same(Track('p.T,q.U', ''), MutationAuto.placeOf(red['p.A.h']));
		Assert.same(Unrun(MutationReach.COMPILE_TIME), MutationAuto.placeOf(red['p.A.g']));
		Assert.same(Track('ALL', 'p.T.testC'), MutationAuto.placeOf(red['p.A.k']));
		Assert.equals(4, red.count(), 'a red test is no member');

		final cut: String = text(false, false, ['p.T.testZ']);
		final twice: String = text(true, false, ['p.T.testA', 'q.U.testD']);
		Assert.same(['p.T.testA', 'q.U.testD'], MutationBase.recordedReach([cut, twice]).red);
		Assert.same(['q.U.testD'], MutationBase.recordedReach([twice, text(true, false, ['q.U.testD', 'q.U.testE'])]).red);
		Assert.same([], MutationBase.recordedReach([twice, text(true, true, [])]).red, 'green once is not broken');
		Assert.same([], MutationBase.recordedReach([]).red);
	}

	/** The base is asked only for the survivors that fail the run: not one the ledger accepts, nor a mutant only a pin asked for. */
	@:pin('control')
	@:killer('M-BASE-ACCEPTED-ASKED', 'M-BASE-CONTROL-ASKED')
	public function testAnAcceptedSurvivorAndAPinsOwnMutantNeverReachTheBase(): Void {
		TempDir.with(dir -> {
			final accepted: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-false', 4, MutationAuto.SURVIVED);
			final pinned: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-true', 5, MutationAuto.SURVIVED);
			final killed: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-true', 6, MutationAuto.KILLED);
			final open: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-true', 7, MutationAuto.SURVIVED);
			final job: AutoJob = jobOf(dir.file('missing'), 'a', 'b', dir.file('work'), null);
			var settled: Array<AutoOutcome> = [];
			final settle: Array<AutoOutcome> -> String = outcomes ->
				CliFixture.captureStdout(() ->
					settled = MutationBase.settle(
						job, outcomes,
						[MutationAutoTest.acceptance('a.B', 'f', 'IfExpr:4', 'condition-false')],
						[pinned.mutant], new MutationLease(Unpooled, 'repo')
					)
				);
			Assert.equals('', settle([accepted, pinned, killed]), 'nothing is looked up on the base');
			Assert.same(['', '', ''], settled.map(o -> o.detail));
			Assert.stringContains('base run: 1 survivor(s) of 1 member(s)', settle([accepted, open, pinned, killed]));
			Assert.same(['', '', ''], [settled[0], settled[2], settled[3]].map(o -> o.detail));
			Assert.equals(MutationAuto.SURVIVED, settled[1].verdict, 'a base that cannot be asked excuses nothing');
			Assert.stringContains('no plan of the base: apq changed b..b failed', settled[1].detail);
		});
	}

	/** An old survivor passes, is listed in its member and counted in the totals, which name none when there is none. */
	@:pin('control')
	@:killer('M-AUTO-OLD-SURVIVOR-FAILS', 'M-AUTO-OLD-SURVIVOR-UNCOUNTED')
	public function testAnOldSurvivorIsReportedAndDoesNotFailTheRun(): Void {
		final old: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-false', 4, MutationAuto.OLD_SURVIVOR, 'at its line 2');
		final passed: AutoReport = MutationAuto.report([old], [], []);
		Assert.equals(0, passed.status);
		Assert.stringContains('OLD-SURVIVOR condition-false', passed.lines[1]);
		Assert.stringContains(
			'0 survived, 0 accepted, 0 equivalent, ${MutationAutoTest.NONE_UNRUN}, 1 old survivor(s) the base has too', passed.lines[0]
		);
		final fresh: AutoOutcome = MutationAutoTest.outcome('a.B.f', 'condition-true', 4, MutationAuto.SURVIVED);
		final failed: AutoReport = MutationAuto.report([old, fresh], [], []);
		Assert.equals(1, failed.status);
		Assert.stringContains('1 survived', failed.lines[0]);
		Assert.equals(-1, MutationAuto.report([fresh], [], []).lines.join('\n').indexOf('old survivor'));
	}

	/** The base's records stand below the gate's verdict store, apart from those of any tip, and nowhere when there is no store. */
	@:pin('control')
	@:killer('M-BASE-STORE-SHARED')
	public function testTheRecordsOfTheBaseStandApart(): Void {
		Assert.equals('logs/verdicts/base', MutationBase.storeOf({ store: 'logs/verdicts', progress: null }));
		Assert.isNull(MutationBase.storeOf({ store: '', progress: null }));
		Assert.isNull(MutationBase.storeOf(null));
	}

	/** The recording of the base is a long step with no verdict: its tests move the row's progress, and a kept one runs none again. */
	@:pin('control')
	@:killer('M-BASE-REACH-SHOWS-NO-SIGN')
	public function testTheRecordingOfTheBaseMovesTheRowsProgress(): Void {
		MutationReachRunTest.withRepo((repo, base, out) -> {
			MutationReachRunTest.change(repo, 'src/p/Probe.hx', MutationReachRunTest.module('Probe', 2));
			final tip: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			final progress: String = '$out.progress';
			final job: AutoJob = jobOf(repo, base, tip, '$out.work', { store: null, progress: progress });
			function recorded(): Null<BaseReach>
				return MutationBase.reachOf(job, ['p.Probe.value'], '$out.kept', new MutationLease(Unpooled, repo));
			Assert.same(
				Track('p.ProbeFixtureTest', 'p.ProbeFixtureTest.testValue'), MutationAuto.placeOf(recorded()?.members['p.Probe.value'])
			);
			Assert.equals('${SliceGate.AUTO_ROW}: p.ProbeFixtureTest', File.getContent(progress));
			FileSystem.deleteFile(progress);
			Assert.notNull(recorded());
			Assert.isFalse(FileSystem.exists(progress));
			Assert.same(['base reach'], job.phases.map(phase -> phase.name));
		});
	}

	/** A commit that cannot be checked out refuses the run by name, and a run that stopped midway leaves no checkout of either commit. */
	@:pin('control')
	@:killer('M-AUTO-BASE-CHECKOUTS-LEFT')
	public function testARunThatStopsLeavesNoCheckoutAndSaysWhy(): Void {
		TempDir.with(dir -> {
			final repo: String = LiveGitTree.make(dir);
			File.saveContent(Path.join([repo, 'a.txt']), 'a');
			LiveGitTree.commit(repo, 'a commit');
			final work: String = dir.file('work');
			final job: AutoJob = jobOf(repo, 'HEAD', 'no-such-commit', work, null);
			switch MutationAuto.checkout(job) {
				case Left(why):
					Assert.stringContains('scratch worktree failed: ', why);
				case Right(_):
					Assert.fail('a commit that is not there was checked out');
			}
			final none: MutantPlan = { mutants: [], controlMutants: [], unmapped: [] };
			final place: Mutant -> AutoPlace = _ -> Unreached;
			var status: Int = -1;
			final refused: String = CliFixture.captureStderr(() ->
				status = MutationAuto.execute(job, none, place, [], new MutationLease(Unpooled, repo), null)
			);
			Assert.equals(2, status);
			Assert.stringContains('scratch worktree failed: ', refused);
			function trees(): Int return cmd('git worktree list --porcelain').at(repo).check().out.split('worktree ').length - 1;
			for (tree in ['gen', 'schema/tree', 'base/gen', 'base/schema/tree'])
				cmd('git worktree add --detach --quiet ${Path.join([work, tree])} HEAD').at(repo).check();
			Assert.equals(5, trees());
			final said: String = CliFixture.captureStderr(() -> MutationAuto.release(job, TmpLifecycle.fromEnv(), 1));
			Assert.stringContains('work files kept in $work', said);
			Assert.equals(1, trees());
		});
	}

	/**
	 * A member no test of the base can reach has the gap there too: the recording that ran no suite for it is whole, is kept, and
	 * certifies no fixture.
	 */
	@:pin('control')
	@:killer('M-BASE-UNRUN-RECORDING-UNBELIEVED')
	public function testAMemberNoTestOfTheBaseReachesIsUnreachedThere(): Void {
		MutationReachRunTest.withRepo((repo, base, out) -> {
			MutationReachRunTest.change(repo, 'src/p/Lone.hx', MutationReachRunTest.module('Lone', 2));
			final tip: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
			final job: AutoJob = jobOf(repo, base, tip, '$out.work', null);
			for (_ in 0...2) {
				final reach: Null<BaseReach> = MutationBase.reachOf(job, ['p.Lone.value'], '$out.kept', new MutationLease(Unpooled, repo));
				Assert.same(Unreached, MutationAuto.placeOf(reach?.members['p.Lone.value']));
				Assert.same([], reach?.red);
			}
			Assert.same(['base reach'], job.phases.map(phase -> phase.name), 'the second call reads the kept one');
			final kept: Array<String> = MutationBase.mapsIn(Path.join(['$out.kept', 'reach', treeOf(repo, base)]));
			Assert.equals(1, kept.length);
			final member: Null<MemberReach> = MutationReach.readMap(kept[0])['p.Lone.value'];
			Assert.notNull(member);
			Assert.isNull(member?.fixturesByClass);
		});
	}

	/** Every mutant of a method `f` of `body`, a line of the file per line from line 5, returning `returned`. */
	private static function mutants(body: Array<String>, returned: String = 'Int'): Array<Mutant> {
		final source: String = ['package pkg;', '', 'class A {', '	function f(a: Int): $returned {']
			.concat(body)
			.concat(['	}', '}', ''])
			.join('\n');
		final callee: String = 'package pkg;\nclass B {\n  public static function take(x: Null<Int>, y: Null<Int>): Void {}\n'
			+ '  public static function give(x: Null<Int>, y: Null<Int>): Void {}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final index: SymbolIndex = IndexScope.over([{ file: FILE, source: source }, { file: 'src/pkg/B.hx', source: callee }], plugin);
		final root: QueryNode = ParseGate.parseOrNull(plugin, source) ?? throw new Exception('the fixture does not parse: $source');
		return switch MutantOperators.ofMethod(TYPE, 'f', source, root, [{ from: 1, to: 100 }], { file: FILE, index: index }) {
			case Left(why): throw new Exception(why);
			case Right(found): found;
		};
	}

	/** The lines of the counterparts in `base` of every mutant `mutator` made in `tip`. */
	private static function counterpartLines(tip: Array<Mutant>, base: Array<Mutant>, mutator: String): Array<Int> {
		final own: Array<Mutant> = tip.filter(m -> m.mutator == mutator);
		Assert.isTrue(own.length > 0, 'no $mutator in the fixture');
		return [ for (m in own) for (found in MutationBase.counterparts(m, tip, base)) found.line ];
	}

	/** A member `name` of the fixture's `Score` whose one condition guards `then`. */
	private static function gated(name: String, then: String, note: String = ''): String {
		return '  public static function $name(a: Int): Int {\n    var sum: Int = 1;\n    if (a > 3) $then;$note\n    return sum;\n  }';
	}

	/** The commit `subject` of the fixture with `members` beside `Score.value` and `tests` in its one test class. */
	private static function committed(repo: String, members: Array<String>, tests: Array<String>, subject: String): String {
		// the engine beside the tree's own pin listing: the one this suite runs with lists automatic pins of its own
		Sys.putEnv('APQ_BIN', Path.join([repo, 'bin/apq.js']));
		final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
		File.saveContent(
			score,
			['package autoexample;', 'class Score {']
				.concat(members)
				.concat(['  public static function value(): Int { return 2; }', '}', ''])
				.join('\n')
		);
		cmd('sh bin/apq fmt --write $score').at(repo).check();
		File.saveContent(
			Path.join([repo, 'test/autoexample/ScoreTest.hx']),
			['package autoexample;', 'class ScoreTest extends utest.Test {'].concat(tests).concat(['}', '']).join('\n')
		);
		LiveGitTree.commit(repo, subject);
		return cmd('git rev-parse HEAD').at(repo).check().out.trim();
	}

	/** Keep, as an earlier round of the gate left it, a whole recording of the base `commit` whose reach `rows` name. */
	private static function baseReach(repo: String, store: String, commit: String, rows: Array<String>): Void {
		final dir: String = Path.join([store, 'base/reach', treeOf(repo, commit)]);
		FileSystem.createDirectory(dir);
		File.saveContent(Path.join([dir, 'earlier.tsv']), '# an earlier tip\n${rows.map(row -> '$REACH_HEAD$row\n').join('')}$WHOLE');
	}

	/** Prime the reach map of `tip` against `base` with `rows`. */
	private static function tipReach(repo: String, base: String, tip: String, rows: Array<String>): Void {
		final tree: String = treeOf(repo, tip);
		final out: String = MutationReach.defaultOut(repo, tree);
		FileSystem.createDirectory(Path.directory(out));
		File.saveContent(out, '# mutation reach of tree $tree against $base\n${rows.join('\n')}\n');
	}

	private static function treeOf(repo: String, commit: String): String {
		return MutationReach.treeOf(repo, commit) ?? throw new Exception('missing fixture tree');
	}

	/** What the whole run of `base`..`tip` prints, answering `status`. */
	private static function ran(
		repo: String, base: String, tip: String, slot: String, store: String, status: Int, ?record: RecordOptions
	): String {
		final options: ResumeOptions = { store: store, progress: null };
		var answered: Int = -1;
		Sys.putEnv('APQ_NO_CONFIG_WARN', null);
		final out: String = CliFixture.captureStdout(() ->
			answered = MutationAuto.run(repo, '$base..$tip', '1', false, slot, options, record)
		);
		Assert.equals(status, answered, out);
		Assert.isNull(Sys.getEnv('APQ_NO_CONFIG_WARN'), 'the suites of the run would inherit it, and a test of the warning be red');
		return out;
	}

	/** The first line of the report `out` that names the member `name` of the fixture, or `name` itself, and `mutator`. */
	private static function rowOf(out: String, name: String, mutator: String): String {
		return out.split('\n').find(line -> mutator == '' ? line.startsWith(name) : line.contains('Score#$name@') && line.contains(mutator))
			?? '';
	}

	/** The job of a run over `base`..`tip` of `repo` that works in `workroot`. */
	private static function jobOf(repo: String, base: String, tip: String, workroot: String, options: Null<ResumeOptions>): AutoJob {
		return {
			repo: repo,
			range: '$base..$tip',
			base: base,
			tip: tip,
			workroot: workroot,
			bins: { apq: '', test: '' },
			jobs: null,
			keep: false,
			slotExecutable: null,
			resumeOptions: options,
			phases: []
		};
	}

}
