package unit.dev;

import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutationArm;
import dev.MutationAuto;
import dev.MutationCheck;
import dev.MutationSlot;

using StringTools;

/**
 * `dev mutation-arm --auto`'s own decisions: where a generated mutant goes before any run, its manifest line, the
 * equivalence of a compiled copy, and the report — the survivors that fail it, the ledger's acceptances, the hung kills,
 * the equivalent share per operator and the wall.
 */
@:nullSafety(Strict) final class MutationAutoTest extends Test {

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
		Assert.equals(
			'member a.B.f: 2 mutant(s), 1 killed (0 hung), 1 survived, 0 accepted, 0 equivalent, 0 not run, 0 error', failing.lines[0]
		);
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

	/** A mutant that hangs a reached test is a kill, counted and listed apart; one the run could not judge fails nothing. */
	@:pin('control')
	@:killer('M-AUTO-HUNG-FAILS')
	public function testAHungMutantIsAKillListedApartAndAnUnrunOneFailsNothing(): Void {
		final report: AutoReport = MutationAuto.report([
			outcome('a.B.f', 'condition-true', 3, MutationSlot.HUNG, 'hung in unit.XTest.testA'),
			outcome('a.B.g', 'delete-statement', 9, MutationAuto.NOT_RUN, 'macro code')
		], [], []);
		Assert.equals(0, report.status);
		Assert.stringContains('1 killed (1 hung)', report.lines[0]);
		Assert.equals('  HUNG       condition-true       line 3  a.B#f@IfExpr:3  hung in unit.XTest.testA', report.lines[1]);
		Assert.stringContains('1 not run', report.lines[2]);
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
				{ name: 'plan', seconds: 2.2, threads: 1 },
				{ name: 'runs', seconds: 10, threads: 4 }
			]
		);
		Assert.same([
			'member a.B.f: 3 mutant(s), 2 killed (0 hung), 0 survived, 0 accepted, 1 equivalent, 0 not run, 0 error',
			'equivalent, dropped unrun: argument-null 0/1, boundary-flip 1/2',
			'total: 3 mutant(s), 2 killed (0 hung), 0 survived, 0 accepted, 1 equivalent, 0 not run, 0 error',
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
		Assert.equals(MutationArm.APPLY_FAIL, MutationAuto.unrun(mutant, null, 1, 2, output)?.verdict, 'no target');
		Assert.equals(MutationAuto.NOT_RUN, MutationAuto.unrun(mutant, target, null, 2, output)?.verdict, 'no copy');
		Assert.equals(MutationAuto.EQUIVALENT, MutationAuto.unrun(mutant, target, 1, 2, output)?.verdict);
		Assert.isNull(MutationAuto.unrun(mutant, target, 1, null, output), 'no identity copy: it runs');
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

	private static function outcome(member: String, mutator: String, line: Int, verdict: String, detail: String = ''): AutoOutcome {
		final dot: Int = member.lastIndexOf('.');
		final mutant: Mutant = {
			address: { type: member.substr(0, dot), member: member.substr(dot + 1), site: 'IfExpr:$line' },
			mutator: mutator,
			line: line,
			find: 'a',
			replace: 'b'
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

}
