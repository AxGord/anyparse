package unit.dev;

import anyparse.query.QueryNode;
import anyparse.query.StdResolver;
import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutantRecheck;
import dev.MutationArm;
import dev.MutationAuto;
import dev.MutationCheck;
import dev.MutationFixtureFile;
import dev.MutationReach;
import dev.MutationResume;
import dev.MutationSchemaBuild;
import dev.MutationSlot;
import dev.ShardFilter;
import devkit.Cmd.cmd;
import devkit.Command;
import devkit.Result;
import haxe.Exception;
import haxe.ds.Either;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/**
 * `dev mutation-arm --auto`'s own decisions: where a generated mutant goes before any run, its manifest line, the
 * equivalence of a compiled copy, and the report — the survivors that fail it, the ledger's acceptances, the hung kills,
 * the equivalent share per operator and the wall.
 */
@:nullSafety(Strict) final class MutationAutoTest extends Test {

	/** The pin listing of a suite whose one control pin names a hand arm, so no automatic pin adds a mutant to the range's. */
	private static final HAND_ARM_LISTING: String = 'console.log("unit.ScoreTest#testScore :: control :: M-SCORE");\n';

	/** The end of a tally none of whose mutants stayed unrun. */
	private static final NONE_UNRUN: String = '0 not compiled, 0 left to an arm, 0 unchecked, 0 error';

	/** A mutant runs on the classes that reach its member, its reached tests first; one no test reaches survives unrun. */
	@:pin('control')
	@:killer('M-AUTO-UNREACHED-RUNS', 'M-AUTO-LOAD-CLASS-FILTERED')
	public function testAMutantRunsOnTheTestsThatReachItsMemberAndOneNoTestReachesSurvivesUnrun(): Void {
		Assert.same(Unrun('the reach map does not name its member'), MutationAuto.placeOf(null));
		Assert.same(Unreached, MutationAuto.placeOf({ classes: [], tests: [], unmapped: [] }));
		Assert.same(Unrun('a; b'), MutationAuto.placeOf({ classes: [], tests: [], unmapped: ['a', 'b'] }));
		Assert.same(
			Track('unit.XTest,unit.YTest', 'unit.XTest.testA,unit.YTest.testB'),
			MutationAuto.placeOf(
				{ classes: ['unit.XTest', '(load)', 'unit.YTest'], tests: ['unit.XTest.testA', 'unit.YTest.testB'], unmapped: [] }
			)
		);
		Assert.same(Track('ALL', ''), MutationAuto.placeOf({ classes: ['(load)'], tests: [], unmapped: [] }), 'reached at load only');
	}

	/** A generated track's manifest line reads back as expecting no failure by name, its reached tests its killers. */
	public function testAGeneratedTrackReadsBackAsExpectingNothingByName(): Void {
		final line: String = MutationAuto.manifestLine('auto.3', '/w/auto.3.patch', 'unit.XTest', 'unit.XTest.testA');
		switch MutationCheck.parseManifest(line, 'm', '/m') {
			case Rows(rows):
				Assert.same([{
					name: 'auto.3',
					patch: '/w/auto.3.patch',
					filter: 'unit.XTest',
					expected: '',
					killers: 'unit.XTest.testA'
				}], rows);
			case Refused(why):
				Assert.fail(why);
		}
	}

	/** A copy whose compiled JS is the identity copy's is equivalent; a changed body or an absent copy is not. */
	@:pin('control')
	@:killer('M-AUTO-EQUIVALENT-ALWAYS')
	public function testACopyCompiledLikeTheIdentityCopyIsEquivalent(): Void {
		final output: String = [
			'a_B.__mut1_f = function(x) {',
			'\treturn x + 1;',
			'};',
			'a_B.__mut2_f = function(x) {',
			'\treturn x + 1;',
			'};',
			'a_B.__mut3_f = function(x) {',
			'\treturn x - 1;',
			'};',
			''
		].join('\n');
		Assert.isTrue(MutationAuto.equivalent(output, 2, 1, 'f'));
		Assert.isFalse(MutationAuto.equivalent(output, 3, 1, 'f'), 'a changed body');
		Assert.isFalse(MutationAuto.equivalent(output, 4, 1, 'f'), 'no copy 4');
		Assert.isFalse(MutationAuto.equivalent(output, 4, 5, 'f'), 'neither copy: nothing to compare');
	}

	/** A survivor fails the run, named with its operator, line and site; the ledger's acceptance of its site lets it pass. */
	@:pin('control')
	@:killer('M-AUTO-SURVIVOR-PASSES', 'M-AUTO-LEDGER-IGNORED')
	public function testASurvivorFailsTheRunUnlessTheLedgerAcceptsItsSite(): Void {
		final outcomes: Array<AutoOutcome> = [
			outcome('a.B.f', 'condition-false', 3, MutationAuto.KILLED),
			outcome('a.B.f', 'return-default', 4, MutationAuto.SURVIVED)
		];
		final failing: AutoReport = MutationAuto.report(outcomes, [], []);
		Assert.equals(1, failing.status);
		Assert.equals('member a.B.f: 2 mutant(s), 1 killed (0 hung), 1 survived, 0 accepted, 0 equivalent, $NONE_UNRUN', failing.lines[0]);
		Assert.equals('  SURVIVED   return-default       line 4  a.B#f@IfExpr:4', failing.lines[1]);
		final accepted: AutoReport = MutationAuto.report(outcomes, [acceptance('a.B', 'f', 'IfExpr:4', 'return-default')], []);
		Assert.equals(0, accepted.status);
		Assert.stringContains('0 survived, 1 accepted', accepted.lines[0]);
		Assert.isTrue(accepted.lines[1].startsWith('  ACCEPTED'), accepted.lines[1]);
		Assert.equals(
			1, MutationAuto.report(outcomes, [acceptance('a.B', 'f', 'IfExpr:4', 'condition-false')], []).status,
			'another operator at the site accepts nothing'
		);
	}

	/** A mutant that hangs a reached test is a kill, counted and listed apart. */
	@:pin('control')
	@:killer('M-AUTO-HUNG-FAILS')
	public function testAHungMutantIsAKillListedApart(): Void {
		final report: AutoReport = MutationAuto.report([
			outcome('a.B.f', 'condition-true', 3, MutationSlot.HUNG, 'hung in unit.XTest.testA')
		], [], []);
		Assert.equals(0, report.status);
		Assert.stringContains('1 killed (1 hung)', report.lines[0]);
		Assert.equals('  HUNG       condition-true       line 3  a.B#f@IfExpr:3  hung in unit.XTest.testA', report.lines[1]);

		Assert.equals(1, MutationAuto.report([outcome('a.B.f', 'x', 1, 'BUILD-FAIL')], [], []).status, 'an error fails the run');
	}

	/** An equivalent mutant is never listed; its share is counted per operator; the wall and thread-seconds sum the phases. */
	@:pin('control')
	@:killer('M-AUTO-EQUIVALENT-UNCOUNTED')
	public function testTheEquivalentShareIsCountedPerOperatorAndTheWallSumsThePhases(): Void {
		final report: AutoReport = MutationAuto.report(
			[
				outcome('a.B.f', 'boundary-flip', 1, MutationAuto.EQUIVALENT),
				outcome('a.B.f', 'boundary-flip', 2, MutationAuto.KILLED),
				outcome('a.B.f', 'argument-null', 3, MutationAuto.KILLED)
			],
			[],
			[
				{ name: 'plan', seconds: 2.2, held: 2.2 },
				{ name: 'runs', seconds: 10, held: 40 }
			]
		);
		Assert.same([
			'member a.B.f: 3 mutant(s), 2 killed (0 hung), 0 survived, 0 accepted, 1 equivalent, $NONE_UNRUN',
			'equivalent, dropped unrun: argument-null 0/1, boundary-flip 1/2',
			'total: 3 mutant(s), 2 killed (0 hung), 0 survived, 0 accepted, 1 equivalent, $NONE_UNRUN',
			'wall 12s (plan 2s, runs 10s), thread-seconds 42'
		], report.lines);
	}

	/** A mutant is decided before any run when its cut did not render, the build holds no copy of it, or it is equivalent. */
	@:pin('control')
	@:killer('M-AUTO-UNRUN-EQUIVALENT-RUNS')
	public function testAMutantIsDecidedUnrunWhenItHasNoCopyOrIsEquivalent(): Void {
		final mutant: Mutant = outcome('a.B.f', 'boundary-flip', 1, '').mutant;
		final output: String = 'a_B.__mut1_f = function() {\n\treturn 1;\n};\na_B.__mut2_f = function() {\n\treturn 1;\n};\n';
		final target: ArmTarget = {
			type: 'a.B',
			method: 'f',
			file: 'src/a/B.hx',
			selector: 'ClassDecl:B >> FnMember:f',
			failure: null
		};
		Assert.equals(MutationArm.APPLY_FAIL, MutationAuto.unrun(mutant, null, Right(1), 2, output)?.verdict, 'no target');
		Assert.equals(
			MutationAuto.NOT_RUN, MutationAuto.unrun(mutant, target, Left(NoForm('a constructor')), 2, output)?.verdict, 'no copy'
		);
		Assert.equals(MutationAuto.EQUIVALENT, MutationAuto.unrun(mutant, target, Right(1), 2, output)?.verdict);
		Assert.isNull(MutationAuto.unrun(mutant, target, Right(1), null, output), 'no identity copy: it runs');
	}

	/** A mutant submitted to the check that came back with no verdict, as a refused check leaves every track, fails the run. */
	@:pin('control')
	@:killer('M-AUTO-NO-VERDICT-FAILS')
	public function testATrackTheCheckGaveNoVerdictFailsTheRun(): Void {
		final mutant: Mutant = outcome('a.B.f', 'boundary-flip', 1, '').mutant;
		final none: AutoOutcome = MutationAuto.tracked(mutant, null);
		Assert.equals(MutationAuto.NO_VERDICT, none.verdict);
		Assert.equals(1, MutationAuto.report([none], [], []).status, 'a refused check is no green run');
		Assert.equals(MutationAuto.KILLED, MutationAuto.tracked(mutant, { verdict: MutationAuto.KILLED, detail: '' }).verdict);
	}

	/** An unusable `--jobs` is refused before the plan: an empty range would otherwise plan nothing and answer 0. */
	@:pin('control')
	@:killer('M-AUTO-JOBS-FIRST')
	public function testAnUnusableJobsCountIsRefusedBeforeThePlan(): Void {
		Assert.equals(2, MutationArm.main(['--auto', 'HEAD..HEAD', '--jobs', '0', '--repo', '.']));
	}

	@:pin('control')
	@:killer('M-AUTO-COMPOSED-SLOT', 'M-AUTO-COMPOSED-STATUS', 'M-AUTO-COMPOSED-BUILD-REFUSAL', 'M-CHECK-SLOT-EXECUTABLE',
		'M-AUTO-CLASS-TIMES-DROPPED')
	public function testTheComposedRunReportsTheSlotVerdictAndReturnsItsStatus(): Void {
		TempDir.with(dir -> withEngineTree(dir, (repo, base, slot) -> {
			final range: String = fixtureRange(repo, base);
			// a run given no pin resolves the tree's own engine and pins it for every engine call the render starts
			final engine: String = Path.join([repo, 'bin/apq.js']);
			Sys.putEnv('APQ_BIN', null);
			assertComposed(repo, range, slot, 0, '1 killed (0 hung), 0 survived');
			Assert.equals(engine, Sys.getEnv('APQ_BIN'), 'the resolved engine of the tree is pinned for the render');
			final cli: Result = cmd('node $slot mutation-arm --auto $range --jobs 1 --repo $repo').at(CliFixture.repoRoot()).run();
			Assert.equals(0, cli.status, cli.out + cli.err);
			Assert.isTrue(cli.out.contains('total: 1 mutant(s), 1 killed (0 hung), 0 survived'), cli.out);

			Sys.putEnv('APQ_AUTO_FIXTURE_LOOSE', '1');
			assertComposed(repo, range, slot, 1, '0 killed (0 hung), 1 survived');

			final failed: String = dir.file('failed-slot.js');
			File.saveContent(
				failed,
				'require("fs").copyFileSync(process.argv.pop() + "/${MutationSlot.CLASS_TIMES}", __dirname + "/seen");\n'
				+ 'process.exitCode = 1;\n'
			);
			final timed: String = MutationReach.treeOf(repo, 'HEAD') ?? throw new Exception('missing fixture tree');
			File.saveContent(MutationReach.timesOf(MutationReach.defaultOut(repo, timed)), '7\t1\tautoexample.ScoreTest\n');
			assertComposed(repo, range, failed, 1, 'RUN-FAIL');
			Assert.equals('7\t1\tautoexample.ScoreTest', File.getContent(dir.file('seen')).trim(), 'the slots get what each class took');
			File.saveContent(Path.join([repo, 'test-js-common.hxml']), '-main MissingFixture\n');
			LiveGitTree.commit(repo, 'break the fixture build');
			final broken: String = fixtureRange(repo, base);
			final err: String = CliFixture.captureStderr(() -> Assert.equals(2, MutationAuto.run(repo, broken, '1', false, slot)));
			Assert.isTrue(err.contains('the composed build failed'), err);
			final tree: String = MutationReach.treeOf(repo, 'HEAD') ?? throw new Exception('missing fixture tree');
			FileSystem.deleteFile(MutationReach.defaultOut(repo, tree));
			final noReach: String = CliFixture.captureStderr(() -> Assert.equals(2, MutationAuto.run(repo, broken, '1', false, slot)));
			Assert.isTrue(noReach.contains('no reach map'), noReach);
		}));
	}

	/**
	 * The whole run says why a mutant of its range has no copy: its own cut does not compile, its member's copy does not compile
	 * uncut either, or no copy stands for its member, which one declared arm of the tree answers for.
	 */
	@:pin('control')
	@:killer('M-AUTO-RUN-REGISTRY-UNREAD')
	public function testTheRunSaysWhyEachMutantOfItsRangeHasNoCopy(): Void {
		TempDir.with(dir -> withEngineTree(dir, (repo, base, slot) -> {
			final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
			File.saveContent(score, [
				'package autoexample;',
				'abstract Score(Int) {',
				'public inline function new(from: Int) { this = from > 0 ? from : 0; }',
				'public static function value(): Int { return 2; }',
				'public static function late(): Int { var kept: Int; kept = 3; return kept; }',
				// only an inline method may assign the value of its abstract, and no copy is inline
				'public inline function raise(): Int { this = 3; return 4; }',
				'}',
				''
			].join('\n'));
			cmd('sh bin/apq fmt --write $score').at(repo).check();
			FileSystem.createDirectory(Path.join([repo, 'test/testkit/arms']));
			File.saveContent(
				Path.join([repo, 'test/testkit/arms/autoexample.json']),
				'{"arms":[{"name":"M-SCORE","type":"autoexample.Score","method":"new","find":"from > 0","replace":"true","note":"n"}]}'
			);
			LiveGitTree.commit(repo, 'add members of each kind');
			final range: String = fixtureRange(repo, base);
			final out: String = CliFixture.captureStdout(() -> Assert.equals(1, MutationAuto.run(repo, range, '1', false, slot)));
			Assert.isTrue(~/BY-ARM .*Score#new@.*no composed form: a constructor; cut by M-SCORE/.match(out), out);
			Assert.isTrue(~/NO-COMPILE .*Score#late@.*does not compile: Local variable kept used without/.match(out), out);
			Assert.isTrue(~/NOT-RUN .*Score#raise@.*the copy of its member without the cut does not compile either/.match(out), out);
			// the reach map names no test of `late`, so the mutant of it that compiles is unchecked as well
			Assert.isTrue(~/; needs a declared arm: autoexample\.Score\.late, autoexample\.Score\.raise$/m.match(out), out);
		}));
	}

	@:pin('control')
	@:killer('M-AUTO-PIN-WRONG-FIXTURE', 'M-AUTO-PIN-EMPTY-PASSES', 'M-AUTO-PIN-NONKILL')
	public function testOnlyTheNamedFixtureOnAKilledMutantOfTheNamedMemberProvesAnAutoPin(): Void {
		final fixture: String = 'test.Fixture.testExact';
		final other: String = 'test.Fixture.testExactOther';
		final member: String = 'pkg.Type.work';
		final pins: Map<String, Array<String>> = [member => [fixture, other]];
		final wrong: AutoOutcome = outcome(member, 'drop-statement', 2, MutationAuto.KILLED);
		final right: AutoOutcome = MutationAuto.tracked(
			wrong.mutant, { verdict: MutationAuto.KILLED, detail: '', failedFixtures: [fixture] }
		);
		final collateral: AutoOutcome = MutationAuto.tracked(
			wrong.mutant, { verdict: MutationAuto.KILLED, detail: '', failedFixtures: [other] }
		);
		final equivalent: AutoOutcome = MutationAuto.tracked(
			wrong.mutant, { verdict: MutationAuto.EQUIVALENT, detail: '', failedFixtures: [fixture] }
		);
		final another: AutoOutcome = outcome('pkg.Type.other', 'drop-statement', 2, MutationAuto.KILLED);
		final anotherKill: AutoOutcome = MutationAuto.tracked(
			another.mutant, { verdict: MutationAuto.KILLED, detail: '', failedFixtures: [fixture] }
		);
		Assert.equals(1, MutationAuto.report([], [], [], [], pins).status);
		Assert.equals(2, MutationAuto.unprovedPins(pins, [wrong, equivalent, anotherKill]).length);
		Assert.same(
			['auto control $fixture: auto:$member killed no runnable non-equivalent mutant'], MutationAuto.unprovedPins(pins, [collateral])
		);
		final survivor: AutoOutcome = outcome(member, 'drop-statement', 6, MutationAuto.SURVIVED);
		Assert.equals(0, MutationAuto.report([right, collateral, survivor], [], [], [survivor.mutant], pins).status);
		Assert.equals(1, MutationAuto.report([right, collateral, survivor], [], [], [], pins).status);
		final range: AutoReport = MutationAuto.report([survivor], [], [], [], pins, [right, collateral]);
		Assert.equals(1, range.status);
		Assert.isFalse(range.lines.join('\n').contains('auto control'), range.lines.join('\n'));

		final missingPins: Map<String, Array<String>> = [member => ['z.Test.testCase', 'a.Test.testCase']];
		final missing: Array<String> = MutationAuto.unprovedPins(missingPins, []);
		Assert.isTrue(missing[0].startsWith('auto control a.Test.testCase:'));
		Assert.isTrue(missing[1].startsWith('auto control z.Test.testCase:'));
	}

	@:pin('control')
	@:killer('M-AUTO-PIN-IGNORE-RECORDED-EVIDENCE', 'M-AUTO-PIN-EMPTY-PLAN-PASSES', 'M-AUTO-PIN-JOINS-PROOF-FIXTURES',
		'M-SHARD-EXACT-TEST-USES-SUBSTRING', 'M-AUTO-PIN-IGNORES-DECLARING-TYPE')
	public function testTheAutoCommandRequiresTheRecordedFixtureOnAnUnchangedMethod(): Void {
		final fixture: String = 'autoexample.ScoreTest.testScore';
		final other: String = '${fixture}Other';
		final exact: ShardToken = ShardFilter.parse(ShardFilter.exactTest(fixture));
		Assert.equals('Score', ShardFilter.parse('test:Score').test);
		Assert.same(['testScore'], ShardFilter.selected('autoexample.ScoreTest', ['testScore', 'testScoreOther'], [exact, exact]));
		Assert.same(
			['testScore'],
			ShardFilter.selected(
				'autoexample.ScoreTest', ['testScore', 'testScoreOther'], [ShardFilter.parse(ShardFilter.exactTest(fixture))]
			)
		);
		Assert.same(
			[], ShardFilter.selected('prefix.autoexample.ScoreTest', ['testScore'], [ShardFilter.parse(ShardFilter.exactTest(fixture))])
		);
		TempDir.with(dir -> {
			final source: String = CliFixture.repoRoot();
			final repo: String = LiveGitTree.make(dir);
			final slot: String = slotExecutable(dir, source);
			final engine: String = dir.file('apq.js');
			final pinned: Null<String> = Sys.getEnv('APQ_BIN');
			File.copy(pinned ?? Path.join([source, 'bin/apq.js']), engine);
			final listing: String = dir.file('test.js');
			overScratchProject(dir, [
				'APQ_BIN' => engine,
				'APQ_MUTATION_SUITE_TIMEOUT' => '5',
				'APQ_AUTO_FIXTURE_LOOSE' => '1',
				'APQ_AUTO_FIXTURE_HANG' => null,
				'APQ_AUTO_FIXTURE_MAIN' => null
			], () -> {
				setupFixture(repo, source, true); // noqa: unused-return-value
				final target: String = 'auto:autoexample.Score.SecondaryScore.value';
				cmd('haxe test-js-common.hxml -js $listing').at(repo).check();
				final pins: Result = cmd('node $listing --list-pins').at(repo).check();
				Assert.isTrue(pins.out.contains('autoexample.ScoreTest#testScore :: control :: $target'), pins.out);

				final command: Command = cmd('node $slot mutation-arm --auto HEAD..HEAD --jobs 1 --repo $repo').at(source);
				final wrong: Result = command.run();
				Assert.equals(1, wrong.status, wrong.out + wrong.err);
				Assert.isTrue(wrong.out.contains('auto control $fixture: $target killed no runnable non-equivalent mutant'), wrong.out);

				Sys.putEnv('APQ_AUTO_FIXTURE_LOOSE', null);
				Sys.putEnv('APQ_AUTO_FIXTURE_HANG', '1');
				final record: RecordOptions = { file: dir.file('mutants-run.json'), recheck: false };
				final proven: String = CliFixture.captureStdout(() ->
					Assert.equals(0, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot, null, record))
				);
				Assert.equals(0, MutantRecheck.read(record.file)?.mutants.length, 'a mutant that only proves a pin is not of the range');
				Assert.isTrue(proven.contains('total: 1 mutant(s), 1 killed (0 hung), 0 survived'), proven);
				Assert.isFalse(proven.contains(', reach '), proven);
				Assert.isFalse(proven.contains('resumed:'), proven);

				final cli: Result = command.run();
				Assert.equals(0, cli.status, cli.out + cli.err);
				Assert.isTrue(cli.out.contains('total: 1 mutant(s), 1 killed (0 hung), 0 survived'), cli.out);

				cmd('haxe test-js-common.hxml -D fixture_both -js $listing').at(repo).check();
				// the hung track stands until the real limit cuts it: whole seconds, and room for the honest track of a loaded machine
				Sys.putEnv('APQ_MUTATION_SUITE_TIMEOUT', '2');
				final half: String = CliFixture.captureStdout(() ->
					Assert.equals(1, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
				);
				Sys.putEnv('APQ_MUTATION_SUITE_TIMEOUT', '5');
				Assert.isTrue(half.contains('1 of the killed hung'), half);
				Assert.isTrue(half.contains('auto control $other: $target killed no runnable non-equivalent mutant'), half);
				Assert.isFalse(half.contains('auto control $fixture:'), half);

				Sys.putEnv('APQ_AUTO_FIXTURE_HANG', null);
				final store: String = dir.file('proof-verdicts');
				final options: ResumeOptions = { store: store, progress: null };
				final both: String = CliFixture.captureStdout(() ->
					Assert.equals(0, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot, options))
				);
				Assert.isTrue(both.contains('2 tracks: 2 killed, 0 survived'), both);
				Assert.isTrue(both.contains('schema builds 2'), both);
				Assert.isTrue(both.contains('test-exact:$fixture'), both);
				Assert.isTrue(both.contains('test-exact:$other'), both);
				Assert.isTrue(both.contains('total: 1 mutant(s), 1 killed (0 hung), 0 survived'), both);
				final reused: Result = command.env(MutationResume.STORE_VAR, store).run();
				Assert.equals(0, reused.status, reused.out + reused.err);
				Assert.stringContains('resumed: 2 verdict(s)', reused.out);
				Assert.stringContains('total: 1 mutant(s), 1 killed (0 hung), 0 survived', reused.out);

				cmd('haxe test-js-common.hxml -D fixture_main -js $listing').at(repo).check();
				Sys.putEnv('APQ_AUTO_FIXTURE_MAIN', '1');
				final primary: String = CliFixture.captureStdout(() ->
					Assert.equals(0, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
				);
				Assert.isTrue(primary.contains('member autoexample.Score.value: 1 mutant(s), 1 killed'), primary);
				Sys.putEnv('APQ_AUTO_FIXTURE_MAIN', null);

				cmd('haxe test-js-common.hxml -D fixture_equivalent -js $listing').at(repo).check();
				final equivalent: String = CliFixture.captureStdout(() -> {
					final diagnostic: String = CliFixture.captureStderr(() ->
						Assert.equals(1, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
					);
					Assert.isFalse(diagnostic.contains('has no tracks'), diagnostic);
				});
				Assert.isTrue(equivalent.contains('member autoexample.Score.SecondaryScore.zero: 1 mutant(s)'), equivalent);
				Assert.isTrue(equivalent.contains('1 equivalent, $NONE_UNRUN'), equivalent);
				Assert.isTrue(equivalent.contains('auto control $fixture: auto:autoexample.Score.SecondaryScore.zero'), equivalent);

				cmd('haxe test-js-common.hxml -D fixture_idle -js $listing').at(repo).check();
				final answer: String = dir.file('empty-result.json');
				final asked: ResumeOptions = { store: null, progress: null, result: answer };
				final empty: String = CliFixture.captureStdout(() ->
					Assert.equals(1, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot, asked))
				);
				final said: Null<RunSummary> = MutationResume.readResult(answer)?.summary;
				Assert.stringContains(said?.plan ?? 'no plan line', empty);
				Assert.stringContains('auto control $fixture:', said?.unproved ?? '');
				Assert.isTrue(empty.contains('0 mutant(s)'), empty);
				Assert.isFalse(empty.contains('total:'), empty);
				Assert.isTrue(empty.contains('auto control $fixture: auto:autoexample.Score.SecondaryScore.idle'), empty);

				File.saveContent(listing, 'console.log("autoexample.ScoreTest#testScore :: control :: auto:autoexample.Score..idle");\n');
				final malformed: String = CliFixture.captureStderr(() ->
					Assert.equals(2, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
				);
				Assert.isTrue(malformed.contains('malformed automatic killer'), malformed);

				File.saveContent(listing, 'process.exitCode = 1;\n');
				final unavailable: String = CliFixture.captureStderr(() ->
					Assert.equals(2, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
				);
				Assert.isTrue(unavailable.contains('cannot list compiled control pins'), unavailable);

				File.saveContent(listing, 'process.exitCode = 0;\n');
				final unpinned: String = CliFixture.captureStdout(() ->
					Assert.equals(0, MutationAuto.run(repo, 'HEAD..HEAD', '1', false, slot))
				);
				Assert.isTrue(unpinned.contains('0 mutant(s)'), unpinned);
			});
		});
	}

	@:pin('control')
	@:killer('M-CHECK-FIXTURE-EVIDENCE-ALWAYS')
	public function testMutationCheckCarriesFixtureNamesWhenItsCallerRequestsThem(): Void {
		TempDir.with(dir -> {
			final repo: String = LiveGitTree.make(dir);
			final slot: String = dir.file('slot.js');
			final patch: String = dir.file('track.patch');
			final manifest: String = dir.file('manifest');
			final name: String = 'example.ScoreTest.testExact';
			MutationFixtureFile.save(dir.file('fixtures.json'), {
				runs: [{
					executed: 1,
					assertions: 1,
					failures: 1,
					successes: 0,
					errors: 0,
					warnings: 0,
					ok: false,
					noTests: false,
					fixtures: [{ name: name, diagnostics: [] }]
				}]
			});
			File.saveContent(slot, [
				"const fs = require('fs');",
				'const root = process.argv[process.argv.length - 1];',
				"fs.writeFileSync(root + '/track.verdict', 'KILLED\\nrecorded\\n');",
				'fs.copyFileSync(__dirname + "/fixtures.json", root + "/track.log${MutationFixtureFile.SUFFIX}");'
			].join('\n'));
			File.saveContent(patch, '');
			File.saveContent(manifest, 'track | $patch | ALL |\n');
			final job: CheckJob = {
				repo: repo,
				manifest: manifest,
				jobs: '1',
				keep: false,
				buildOnly: false,
				killerFirst: false,
				schema: null,
				base: 'HEAD',
				fixtureEvidence: false
			};
			final previous: Null<String> = Sys.getEnv('APQ_MUTATION_NO_FIXTURE_CACHE');
			CliFixture.always(() -> Sys.putEnv('APQ_MUTATION_NO_FIXTURE_CACHE', previous), () -> {
				Sys.putEnv('APQ_MUTATION_NO_FIXTURE_CACHE', '1');
				final plain: CheckOutcome = MutationCheck.check(job, slot);
				Assert.equals(0, plain.status);
				Assert.same([], plain.verdicts['track']?.failedFixtures);
				job.fixtureEvidence = true;
				final exact: CheckOutcome = MutationCheck.check(job, slot);
				Assert.equals(0, exact.status);
				Assert.same([name], exact.verdicts['track']?.failedFixtures);
			});
		});
	}

	@:pin('control')
	@:killer('M-AUTO-PIN-JOINS-PROOF-FIXTURES', 'M-AUTO-PIN-IGNORE-RECORDED-EVIDENCE')
	@:access(dev.MutationAuto)
	public function testExactProofTracksShareTheCopyAndKeepTheRangeVerdict(): Void {
		TempDir.with(dir -> {
			final work: String = dir.file('.');
			final member: String = 'pkg.Type.work';
			final first: String = 'pkg.ProofTest.testFirst';
			final second: String = 'pkg.ProofTest.testSecond';
			final asked: Map<String, Array<String>> = [member => [first, second]];
			final reached: Map<String, MemberReach> = [
				member => { classes: ['pkg.ReachTest'], tests: ['pkg.ReachTest.testRun'], unmapped: [] },
				'pkg.Type.unreached' => { classes: [], tests: [], unmapped: [] }
			];
			final survived: AutoOutcome = outcome(member, 'return-default', 1, MutationAuto.SURVIVED);
			final equivalent: AutoOutcome = outcome(member, 'condition-false', 2, MutationAuto.EQUIVALENT);
			final absent: Null<AutoOutcome> = null;
			final copy: Null<Int> = 17;
			final tracks: Array<AutoTrack> = [
				{
					name: 'auto.1',
					mutant: survived.mutant,
					copy: copy,
					range: true,
					decided: absent,
					proofs: []
				},
				{
					name: 'auto.2',
					mutant: equivalent.mutant,
					copy: copy,
					range: false,
					decided: equivalent,
					proofs: []
				},
				{
					name: 'auto.3',
					mutant: outcome('pkg.Type.unreached', 'return-default', 3, MutationAuto.SURVIVED).mutant,
					copy: copy,
					range: true,
					decided: absent,
					proofs: []
				},
				{
					name: 'auto.4',
					mutant: outcome('pkg.Type.unmapped', 'return-default', 4, MutationAuto.NOT_RUN).mutant,
					copy: copy,
					range: true,
					decided: absent,
					proofs: []
				}
			];
			final map: String = dir.file('map');
			final candidates: String = dir.file('candidates');
			File.saveContent(map, 'auto.1 17\n');
			File.saveContent(candidates, 'auto.1\n');
			final place: Mutant -> AutoPlace = mutant -> MutationAuto.placeOf(reached[MutationAuto.memberOf(mutant)]);
			final lines: Array<String> = MutationAuto.placeTracks(work, work, tracks, place, asked);
			final patch: String = Path.join([work, 'auto.1.patch']);
			Assert.same([
				MutationAuto.manifestLine('auto.1.proof.0', patch, 'test-exact:$first', ''),
				MutationAuto.manifestLine('auto.1.proof.1', patch, 'test-exact:$second', ''),
				MutationAuto.manifestLine('auto.1', patch, 'pkg.ReachTest', 'pkg.ReachTest.testRun')
			], lines);
			final copies: String = 'auto.1 17\nauto.1.proof.0 17\nauto.1.proof.1 17\n';
			final names: String = 'auto.1\nauto.1.proof.0\nauto.1.proof.1\n';
			Assert.equals(copies, File.getContent(map));
			Assert.equals(names, File.getContent(candidates));

			final verdicts: Map<String, TrackVerdict> = [
				'auto.1' => { verdict: MutationAuto.SURVIVED, detail: 'range passed' },
				'auto.1.proof.0' => { verdict: MutationAuto.KILLED, detail: 'proof failed', failedFixtures: [first] },
				'auto.1.proof.1' => { verdict: MutationAuto.KILLED, detail: 'proof failed', failedFixtures: [second] }
			];
			final proofs: Array<AutoOutcome> = [];
			final outcomes: Array<AutoOutcome> = MutationAuto.outcomesOf(tracks, verdicts, proofs);
			Assert.same([
				MutationAuto.SURVIVED,
				MutationAuto.EQUIVALENT,
				MutationAuto.SURVIVED,
				MutationAuto.NOT_RUN
			], outcomes.map(run -> run.verdict));
			Assert.equals('range passed', outcomes[0].detail);
			Assert.equals('no test reaches its member', outcomes[2].detail);
			Assert.equals('the reach map does not name its member', outcomes[3].detail);
			Assert.same([], MutationAuto.unprovedPins(asked, proofs));

			Assert.same([], MutationAuto.placeTracks(work, work, [], place, []));
			Assert.equals(copies, File.getContent(map));
			Assert.equals(names, File.getContent(candidates));
		});
	}

	private static function outcome(member: String, mutator: String, line: Int, verdict: String, detail: String = ''): AutoOutcome {
		final dot: Int = member.lastIndexOf('.');
		final mutant: Mutant = {
			address: { type: member.substr(0, dot), member: member.substr(dot + 1), site: 'IfExpr:$line' },
			mutator: mutator,
			line: line,
			find: 'a',
			replace: 'b',
			code: { part: new QueryNode('IdentExpr', 'a', []), detail: '', around: [] }
		};
		return {
			member: member,
			mutant: mutant,
			verdict: verdict,
			detail: detail
		};
	}

	private static function acceptance(type: String, member: String, site: String, mutator: String): MutantEntry {
		return {
			document: 'a.json',
			position: 0,
			record: {
				type: type,
				member: member,
				mutator: mutator,
				site: site,
				hash: 'h',
				reason: 'a reason of six words or more'
			}
		};
	}

	private static function slotExecutable(dir: TempDir, root: String): String {
		final built: String = Path.join([root, 'bin/dev.js']);
		if (FileSystem.exists(built)) return built;
		final slot: String = dir.file('dev.js');
		cmd('haxe tools/dev-common.hxml -D analyzer-optimize -js $slot').at(root).check();
		return slot;
	}

	private static function setupFixture(repo: String, source: String, structured: Bool = false): String {
		for (folder in ['bin', 'src/autoexample', 'test/autoexample']) FileSystem.createDirectory(Path.join([repo, folder]));
		for (script in ['apq', 'hxq']) File.copy(Path.join([source, 'bin', script]), Path.join([repo, 'bin', script]));
		final reporter: String = structured ? '-cp $source/test\n-cp $source/src\n-cp $source/tools/src\n' : '';
		if (structured) {
			FileSystem.createDirectory(Path.join([repo, 'test/testkit/arms']));
			File.saveContent(Path.join([repo, 'test/testkit/arms/autoexample.json']), '{"arms":[]}');
			File.copy(Path.join([source, 'test/testkit/TestRegistry.hx']), Path.join([repo, 'test/testkit/TestRegistry.hx']));
		}
		File.saveContent(
			Path.join([repo, 'test-js-common.hxml']),
			'$reporter-cp src\n-cp test\n-lib hxnodejs\n-lib utest\n-main autoexample.FixtureSuite\n'
		);
		File.saveContent(Path.join([repo, 'test/autoexample/FixtureSuite.hx']), [
			'package autoexample;',
			'class FixtureSuite {',
			'  static function main() {',
			'    final runner = new utest.Runner();',
			structured
				? '    if (Sys.args().contains("--list-pins")) { for (pin in testkit.TestRegistry.pins()) Sys.println(pin); return; }'
				: '    if (Sys.args().contains("--list-pins")) return;',
			structured ? '    register(runner);' : '    runner.addCase(new autoexample.ScoreTest());',
			'    var executed = 0;',
			'    runner.onTestComplete.add(_ -> executed++);',
			"    runner.onComplete.add(_ -> Sys.println('tests executed: ' + executed));",
			structured
				? '    testkit.MutationFixtureRecording.follow(runner, testkit.MutationFixtureRecording.takePath(), () -> executed);' : '',
			'    utest.ui.Report.create(runner);',
			'    runner.run();',
			'  }',
			structured
				? '  static function register(runner: utest.Runner) {\n    final filters = [for (f in (Sys.getEnv("APQ_TEST") '
					+ '?? "").split(",")) if (f != "") dev.ShardFilter.parse(f)];\n    testkit.TestRegistry.addAll(test -> {\n'
					+ '      final score = cast(test, autoexample.ScoreTest);\n      final names = ["testScore", "testScoreOther"];\n'
					+ '      final selected = filters.length == 0 ? names : dev.ShardFilter.selected("autoexample.ScoreTest", names, '
					+ 'filters) ?? names;\n      score.shared = selected.length > 1;\n      runner.addCase(score, "setup", "teardown", '
					+ '"test", new EReg("[.](" + selected.join("|") + ")$$", ""));\n    });\n  }'
				: '',
			'}',
			''
		].join('\n'));
		File.saveContent(Path.join([repo, 'test/autoexample/ScoreTest.hx']), [
			'package autoexample;',
			'class ScoreTest extends utest.Test {',
			structured ? '  public var shared: Bool = false;' : '',
			structured
				? [
					'  @:pin("control")',
					'  #if fixture_idle',
					'  @:killer("auto:autoexample.Score.SecondaryScore.idle")',
					'  #elseif fixture_equivalent',
					'  @:killer("auto:autoexample.Score.SecondaryScore.zero")',
					'  #elseif fixture_main',
					'  @:killer("auto:autoexample.Score.value")',
					'  #else',
					'  @:killer("auto:autoexample.Score.SecondaryScore.value")',
					'  #end'
				].join('\n')
				: '',
			'  public function testScore() {',
			"    final minimum = Sys.getEnv('APQ_AUTO_FIXTURE_LOOSE') == '1' ? 0 : 2;",
			structured
				? [
					'    final value = Sys.getEnv("APQ_AUTO_FIXTURE_MAIN") == "1" ? Score.value() : Score.SecondaryScore.value();',
					'    utest.Assert.isTrue(value >= minimum);',
					'    utest.Assert.equals(0, Score.SecondaryScore.zero());'
				].join('\n')
				: '    utest.Assert.isTrue(Score.value() >= minimum);',
			'  }',
			structured
				? '  #if fixture_both\n  @:pin("control") @:killer("auto:autoexample.Score.SecondaryScore.value")\n  #end\n'
					+ '  public function testScoreOther() {\n    if (shared || Sys.getEnv("APQ_AUTO_FIXTURE_HANG") == "1")\n'
					+ '      js.Syntax.code("Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 15000)");\n'
					+ '    utest.Assert.equals(2, Score.SecondaryScore.value());\n  }'
				: '',
			'}',
			''
		].join('\n'));
		final score: String = Path.join([repo, 'src/autoexample/Score.hx']);
		final program: String = [
			'package autoexample;',
			structured
				? 'class Score { public static function value(): Int { return 2; } }\nclass SecondaryScore {' : 'abstract Score(Int) {',
			'public static function value(): Int {',
			'return VALUE;',
			'}',
			structured ? 'public static function idle(): Void {}\npublic static function zero(): Int { return 2 - 2; }' : '',
			'}',
			''
		].join('\n');
		File.saveContent(score, program.replace('VALUE', '1'));
		cmd('sh bin/apq fmt --write $score').at(repo).check();
		LiveGitTree.commit(repo, 'add the fixture');
		final base: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
		File.saveContent(score, File.getContent(score).replace('return 1;', 'return 2;'));
		LiveGitTree.commit(repo, 'raise the score');
		return base;
	}

	/** Prime the cache with this fixture's reach so the test exercises the composed execution of its tracks. */
	private static function fixtureRange(repo: String, base: String): String {
		final tip: String = cmd('git rev-parse HEAD').at(repo).check().out.trim();
		final tree: String = MutationReach.treeOf(repo, tip) ?? throw new Exception('missing fixture tree');
		final out: String = MutationReach.defaultOut(repo, tree);
		FileSystem.createDirectory(Path.directory(out));
		File.saveContent(
			out, '# mutation reach of tree $tree against $base\nreach\tautoexample.Score.value\tautoexample.ScoreTest\ttestScore\n'
		);
		return '$base..$tip';
	}

	private static function assertComposed(repo: String, range: String, slot: String, status: Int, verdict: String): Void {
		final out: String = CliFixture.captureStdout(() -> {
			final ran: Int = MutationAuto.run(repo, range, '1', false, slot);
			Assert.equals(status, ran);
		});
		Assert.isTrue(out.contains(verdict), out);
		Assert.isTrue(out.contains('total: 1 mutant(s)'), out);
		Assert.isTrue(out.contains(', reach '), out);
	}

	/**
	 * `body` run as a tool over a scratch project in `dir`, with `vars` set over the common ones: its scratch below `dir`, a
	 * repeated compile answered once (`CompileOnce`), and no std in the index the planner types the mutated operands with,
	 * because a fixture of `Int` constants names nothing of it.
	 */
	private static function overScratchProject(dir: TempDir, vars: Map<String, Null<String>>, body: () -> Void): Void {
		final scratch: String = dir.file('auto-work');
		FileSystem.createDirectory(scratch);
		final env: Map<String, Null<String>> = [
			'TMPDIR' => scratch,
			'APQ_NO_CONFIG_WARN' => '1',
			'APQ_NO_STD' => '1',
			'APQ_MUTATION_NO_FIXTURE_CACHE' => '1',
			'APQ_MUTATION_NO_SERVER' => '1',
			'APQ_MUTATION_SCHEMA_ROUNDS' => null,
			'APQ_AUTO_FIXTURE_LOOSE' => null
		];
		for (name => value in vars) env[name] = value;
		CliFixture.always(
			StdResolver.resetCache, () -> CliFixture.withEnvironment(env, () -> {
				StdResolver.resetCache();
				CompileOnce.during(body);
			})
		);
	}

	/**
	 * `body` run over the committed fixture project of `setupFixture`, with an engine and a hand-arm listing of its own in `bin`
	 * that git ignores: it gets the repository, the commit before the fixture's change and the slot executable.
	 */
	private static function withEngineTree(dir: TempDir, body: (repo: String, base: String, slot: String) -> Void): Void {
		final source: String = CliFixture.repoRoot();
		final repo: String = LiveGitTree.make(dir);
		final slot: String = slotExecutable(dir, source);
		final pin: String = Sys.getEnv('APQ_BIN') ?? Path.join([source, 'bin/apq.js']);
		overScratchProject(dir, ['APQ_BIN' => pin, 'APQ_AUTO_REBUILD' => '0'], () -> {
			final base: String = setupFixture(repo, source);
			File.copy(pin, Path.join([repo, 'bin/apq.js']));
			File.saveContent(Path.join([repo, 'bin/test.js']), HAND_ARM_LISTING);
			FileSystem.createDirectory(Path.join([repo, '.git/info']));
			// the reach maps a run keeps are no part of a commit there, as in this repository
			File.saveContent(Path.join([repo, '.git/info/exclude']), 'bin/*.js\n.claude/backups/\n');
			body(repo, base, slot);
		});
	}

}
