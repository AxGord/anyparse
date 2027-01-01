package dev;

import anyparse.core.PoolLease;
import anyparse.query.ArmTypePath;
import anyparse.util.Compare;
import dev.ArmRegistry.ArmRecord;
import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutantOperators.MutantPlan;
import dev.MutantRecheck.RecordOptions;
import dev.MutantSite.MutantAddress;
import dev.MutationArm.ArmBinaries;
import dev.MutationArm.ArmCut;
import dev.MutationArm.ArmJob;
import dev.MutationArm.ArmTarget;
import dev.MutationArm.SchemaPlan;
import dev.MutationCheck.CheckOutcome;
import dev.MutationCheck.TrackVerdict;
import dev.MutationReach.MemberReach;
import dev.MutationReach.ReachMap;
import dev.MutationResume.RunSummary;
import dev.MutationSchemaBuild.ComposedBuild;
import dev.MutationSchemaBuild.CopyLoss;
import devkit.AutoKiller;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.TmpLifecycle;
import haxe.Exception;
import haxe.ds.Either;
import haxe.io.Path;
import js.node.Os;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;
using anyparse.util.Groups;

/** Where a generated mutant goes before any run: a track over the tests that reach its member, or no run at all. */
enum AutoPlace {

	/** A track: its `APQ_TEST` filter (the classes that reach its member) and the reached tests it runs first. */
	Track(filter: String, killers: String);

	/** No test reaches its member: it survives without a run. */
	Unreached;

	/** It cannot be run, and why. */
	Unrun(why: String);

}

/** One generated mutant's end: the member it lives in, the mutant, its verdict label and the detail. */
typedef AutoOutcome = {
	final member: String;
	final mutant: Mutant;
	final verdict: String;
	final detail: String;
	final ?failedFixtures: Array<String>;
}

/** A run's report: its lines, those its gate's table shows, what fails it (a row per open mutant or pin) and the status it answers. */
typedef AutoReport = {
	final lines: Array<String>;
	final summary: RunSummary;
	final open: Array<String>;
	final status: Int;
}

/** One phase of a run: its name, its wall in seconds and the thread-seconds it held. */
typedef AutoPhase = { final name: String; final seconds: Float; final held: Float; }

/** A generated mutant and the tracks that can supply its verdicts. */
typedef AutoTrack = {
	final name: String;
	final mutant: Mutant;
	final copy: Null<Int>;
	final range: Bool;
	var decided: Null<AutoOutcome>;
	final proofs: Array<{ name: String, fixture: String }>;
}

/** One `--auto` run: the repository, the two commits, the work directory and what the run was asked. */
typedef AutoJob = {

	final repo: String;
	final range: String;
	final base: String;
	final tip: String;
	final workroot: String;
	final bins: ArmBinaries;
	final jobs: Null<String>;
	final keep: Bool;
	final slotExecutable: Null<String>;
	final resumeOptions: Null<MutationResume.ResumeOptions>;
	final phases: Array<AutoPhase>;

	/** Where the run keeps its verdicts, when its caller wants them kept. */
	final ?record: RecordOptions;

}

/** The mutants of one run that go to the check: how each is placed, and the commit's checkout their cuts are rendered in. */
typedef AutoScope = {
	final range: Array<Mutant>;
	final mutants: Array<Mutant>;
	final place: Mutant -> AutoPlace;
	final pins: Map<String, Array<String>>;
	final gen: String;
	final started: Float;
}

/**
 * `dev mutation-arm --auto <base>..<tip>`: the one answer to "which generated mutants of a commit range do the tests that
 * reach their member kill". The mutants of `MutantOperators.planOf` become arms with no `@:killer`, composed into one build
 * (`MutationSchemaBuild`) beside an identity copy of each mutated member; a mutant whose compiled copy is the identity
 * copy's is equivalent and dropped unrun; the rest run killer-first (`MutationCheck`) on the tests the reach map
 * (`MutationReach`) recorded for their member. A survivor fails the run unless the ledger (`MutantLedger`) accepts its site or
 * the same mutation survives on the range's base too (`MutationBase`).
 */
@:nullSafety(Strict) final class MutationAuto {

	public static final KILLED: String = 'KILLED';
	public static final SURVIVED: String = 'SURVIVED';

	/** A survivor the ledger accepts. */
	public static final ACCEPTED: String = 'ACCEPTED';

	/** A survivor whose mutation no test of the base kills there either: a gap the range did not make. */
	public static final OLD_SURVIVOR: String = 'OLD-SURVIVOR';

	/** A mutant whose compiled copy is the unmutated member's: no test can tell it apart. */
	public static final EQUIVALENT: String = 'EQUIVALENT';

	/** A mutant whose own cut does not compile: no program holds it, so there is nothing to test. */
	public static final NOT_COMPILED: String = 'NO-COMPILE';

	/**
	 * A mutant nothing checked: the composed build has no form for it, though its cut may well compile, or nobody recorded what
	 * reaches its member. It fails the run until a declared arm cuts its member (`BY_ARM`).
	 */
	public static final NOT_RUN: String = 'NOT-RUN';

	/** A mutant that did not run, of a member a declared arm cuts: the gate's arms row kills that arm with a build of its own. */
	public static final BY_ARM: String = 'BY-ARM';

	/** A submitted mutant the check gave no verdict, as a refused check leaves every track: an error, it fails the run. */
	public static final NO_VERDICT: String = 'NO-VERDICT';

	private static inline final VERDICT_WIDTH: Int = 10;
	private static inline final OPERATOR_WIDTH: Int = 20;
	private static final TRACK_PREFIX: String = 'auto.';
	private static final IDENTITY_PREFIX: String = 'identity.';

	/** Run the generated mutants of `range` and print the report; answers 0, 1 when a survivor or an error stands, 2 on a refusal. */
	public static function run(
		repo: String, range: String, jobs: Null<String>, keep: Bool, ?slotExecutable: String, ?resumeOptions: MutationResume.ResumeOptions,
		?record: RecordOptions
	): Int {
		MutationResume.saveResult(resumeOptions?.result, 0);
		switch MutationCheck.jobsFor(jobs, PoolLease.threads(), Os.cpus().length, Os.totalmem()) {
			case Unusable(why):
				return refuse(why);
			case Count(_, _):
		}
		final started: Float = Sys.time();
		final ends: Array<String> = range.split('..');
		final base: Null<String> = ends.length == 2 ? MutantOperators.revision(repo, ends[0]) : null;
		final tip: Null<String> = ends.length == 2 ? MutantOperators.revision(repo, ends[1]) : null;
		if (base == null || tip == null) return refuse('"$range" is no <base>..<tip> of two commits');
		final bins: Null<ArmBinaries> = MutationArm.binaries(repo);
		if (bins == null) return 2;
		final from: String = base;
		final to: String = tip;
		final binaries: ArmBinaries = bins;
		final dirs: TmpLifecycle = TmpLifecycle.fromEnv();
		final job: AutoJob = {
			repo: repo,
			range: range,
			base: from,
			tip: to,
			workroot: dirs.claimAfterSweep(MutationArm.WORK_PREFIX, repo),
			bins: binaries,
			jobs: jobs,
			keep: keep,
			slotExecutable: slotExecutable,
			resumeOptions: resumeOptions,
			phases: [],
			record: record
		};
		final status: Int = try {
			planned(job, started);
		} catch (exception: Exception) {
			release(job, dirs, 1);
			throw exception;
		};
		release(job, dirs, status);
		return status;
	}

	/** Where a mutant of a member the reach map records as `reach` goes. */
	public static function placeOf(reach: Null<MemberReach>): AutoPlace {
		if (reach == null) return Unrun('the reach map does not name its member');
		if (reach.classes.length == 0) return reach.unmapped.length > 0 ? Unrun(reach.unmapped.join('; ')) : Unreached;
		final classes: Array<String> = reach.classes.filter(c -> !c.startsWith('('));
		return Track(classes.length == 0 ? 'ALL' : classes.join(','), reach.tests.join(','));
	}

	/** The manifest line of a generated mutant's track: nothing expected by name, its `killers` run first. */
	public static function manifestLine(name: String, patch: String, filter: String, killers: String): String {
		return '$name | $patch | $filter | ${MutationCheck.REACH_MARK}$killers';
	}

	/** Whether copy `id` of `method` compiles to the same JS as the identity copy `identity` in the composed build's `output`. */
	public static function equivalent(output: String, id: Int, identity: Int, method: String): Bool {
		final copy: Null<String> = MutationSchemaBuild.copyOf(output, id, method);
		return copy != null && copy == MutationSchemaBuild.copyOf(output, identity, method);
	}

	/**
	 * The report of a run's `outcomes`: per member its counts and every mutant no test killed, the equivalent share per
	 * operator, the totals, and each phase's wall with the thread-seconds they held. A survivor `ledger` does not accept
	 * and an error fail it.
	 */
	public static function report(
		outcomes: Array<AutoOutcome>, ledger: Array<MutantEntry>, phases: Array<AutoPhase>, ?controlMutants: Array<Mutant>,
		?pins: Map<String, Array<String>>, ?proofs: Array<AutoOutcome>
	): AutoReport {
		final lines: Array<String> = [];
		final members: Array<String> = [];
		for (o in outcomes) members.pushUnique(o.member);
		final totals: Map<String, Int> = [];
		final open: Array<String> = [];
		for (member in members) {
			final own: Array<AutoOutcome> = outcomes.filter(o -> o.member == member);
			final counts: Map<String, Int> = [];
			final rows: Array<String> = [];
			for (o in own) {
				final verdict: String = o.verdict == SURVIVED && MutantLedger.accepts(ledger, o.mutant.address, o.mutant.mutator)
					? ACCEPTED : o.verdict;
				counts[verdict] = (counts[verdict] ?? 0) + 1;
				totals[verdict] = (totals[verdict] ?? 0) + 1;
				final row: String = '${verdict.rpad(' ', VERDICT_WIDTH)} ${o.mutant.mutator.rpad(' ', OPERATOR_WIDTH)} line ${o.mutant.line}  '
					+ MutantSite.spell(o.mutant.address)
					+ (o.detail == '' ? '' : '  ${o.detail}');
				if (fails(verdict) && !(controlMutants ?? []).contains(o.mutant)) open.push(row);
				if (verdict != KILLED && verdict != EQUIVALENT) rows.push('  $row');
			}
			lines.push('member $member: ${own.length} mutant(s), ${tallyOf(counts)}');
			for (row in rows) lines.push(row);
		}
		final operators: Array<String> = [];
		for (o in outcomes) operators.pushUnique(o.mutant.mutator);
		operators.sort(Compare.compareString);
		final shares: Array<String> = operators.map(op -> {
			final made: Array<AutoOutcome> = outcomes.filter(o -> o.mutant.mutator == op);
			'$op ${made.count(o -> o.verdict == EQUIVALENT)}/${made.length}';
		});
		final equivalent: String = 'equivalent, dropped unrun: ${shares.join(', ')}';
		final total: String = 'total: ${outcomes.length} mutant(s), ${tallyOf(totals)}${uncheckedNote(outcomes, controlMutants)}';
		var wall: Float = 0;
		var held: Float = 0;
		for (phase in phases) {
			wall += phase.seconds;
			held += phase.held;
		}
		final took: String = 'wall ${Math.round(wall)}s ('
			+ phases.map(p -> '${p.name} ${Math.round(p.seconds)}s').join(', ')
			+ '), thread-seconds ${Math.round(held)}';
		final missing: Array<String> = pins == null ? [] : unprovedPins(pins, proofs ?? outcomes);
		return {
			lines: lines.concat([equivalent, total, took]).concat(missing),
			summary: {
				total: total,
				wall: took,
				equivalent: equivalent,
				unproved: missing[0]
			},
			open: open.concat(missing),
			status: open.length + missing.length > 0 ? 1 : 0
		};
	}

	/**
	 * The end of a mutant decided before any run, or null when it runs: its cut did not render, the composed build holds no
	 * `copy` of it, for its own compile error or for another reason, or its copy compiles to the identity copy's JS in `output`.
	 */
	public static function unrun(
		mutant: Mutant, target: Null<ArmTarget>, copy: Either<CopyLoss, Int>, identity: Null<Int>, output: String
	): Null<AutoOutcome> {
		final failure: Null<String> = target == null ? 'no target' : target.failure;
		return if (failure != null) outcome(mutant, MutationArm.APPLY_FAIL, failure) else switch copy {
			case Left(NotCompiled(message)): outcome(mutant, NOT_COMPILED, 'does not compile: $message');
			case Left(NoForm(why)): outcome(mutant, NOT_RUN, 'no composed form: $why');
			case Right(id) if (identity != null && equivalent(output, id, identity, mutant.address.member)):
				outcome(mutant, EQUIVALENT, '');
			case Right(_): null;
		};
	}

	/**
	 * The copy the composed build holds of the mutant whose plan row is `row` (null when its file is not composed), as `ids`
	 * names it, or why it holds none. An error in a copy speaks for the cut only while the member's identity copy `identity`
	 * compiles: where that one fails too, the composed form is what does not compile.
	 */
	public static function copyIn(id: Null<Int>, row: Null<Int>, identity: Null<Int>, losses: Map<Int, CopyLoss>): Either<CopyLoss, Int> {
		if (id != null) return Right(id);
		if (row == null) return Left(NoForm(MutationReach.MACRO_CODE));
		return Left( switch identity == null ? null : losses[identity] {
			case NotCompiled(message): NoForm('the copy of its member without the cut does not compile either: $message');
			case _: losses[row] ?? NoForm('the composed build names no reason');
		});
	}

	/** `end`, or for a mutant that did not run the same end left to the arms `armed` lists for its member (`armsByMember`). */
	public static function leftToArm(end: AutoOutcome, armed: Map<String, Array<String>>): AutoOutcome {
		final address: MutantAddress = end.mutant.address;
		final arms: Null<Array<String>> = end.verdict == NOT_RUN ? armed[ArmTypePath.graphMember(address.type, address.member)] : null;
		return arms == null ? end : outcome(end.mutant, BY_ARM, '${end.detail}; cut by ${arms.join(', ')}');
	}

	/** The names of the declared arms `records` holds, by the member each cuts (`GateArms.cutOf`). */
	public static function armsByMember(records: Array<ArmRecord>): Map<String, Array<String>> {
		final armed: Map<String, Array<String>> = [];
		for (record in records) {
			final member: Null<String> = GateArms.cutOf(record);
			if (member != null) armed.push(member, record.key);
		}
		return armed;
	}

	/**
	 * The outcome of a mutant submitted to the check: its verdict, or NO-VERDICT
	 * when the check gave it none, so a refused check never reads as a green run.
	 */
	public static function tracked(mutant: Mutant, ran: Null<TrackVerdict>, ?fixture: String): AutoOutcome {
		return ran == null ? outcome(mutant, NO_VERDICT, 'the check gave it no verdict') : {
			member: memberOf(mutant),
			mutant: mutant,
			verdict: ran.verdict,
			detail: ran.detail,
			failedFixtures: (ran.failedFixtures ?? []).filter(failed -> fixture == null || failed == fixture)
		};
	}

	/** A pin is proved by the result row of its own fixture on a runnable mutant of its member. */
	public static function unprovedPins(pins: Map<String, Array<String>>, outcomes: Array<AutoOutcome>): Array<String> {
		final missing: Array<String> = [];
		for (member => fixtures in pins) {
			final killed: Array<String> = [
				for (o in outcomes)
					if (o.member == member && o.verdict == KILLED && o.failedFixtures != null)
						for (fixture in o.failedFixtures) fixture
			];
			for (fixture in fixtures) if (!killed.contains(fixture))
				missing.push('auto control $fixture: auto:$member killed no runnable non-equivalent mutant');
		}
		missing.sort(Compare.compareString);
		return missing;
	}

	/**
	 * The reach map of the job's range, recorded unless it is kept; the
	 * suite of a recording moves the progress file the job's gate watches.
	 */
	public static function reachMap(job: AutoJob, lease: MutationLease): Null<String> {
		final started: Float = Sys.time();
		final map: Null<ReachMap> = MutationReach.recorded(job.repo, job.tip, job.base, null, MutationResume.signOf(job.resumeOptions));
		if (map == null) return null;
		final seconds: Float = Sys.time() - started;
		job.phases.push({ name: 'reach', seconds: seconds, held: lease.held(seconds, lease.reaching(), map.ran) });
		return map.text;
	}

	public static function memberOf(mutant: Mutant): String {
		return '${mutant.address.type}.${mutant.address.member}';
	}

	/**
	 * The ends of the scope's mutants, rendered, built together and checked, the proofs of pins added to `proofs`; the reason when they
	 * could not be rendered or built.
	 */
	public static function submitted(
		job: AutoJob, scope: AutoScope, lease: MutationLease, proofs: Array<AutoOutcome>
	): Either<String, Array<AutoOutcome>> {
		final mutants: Array<Mutant> = scope.mutants;
		final pins: Map<String, Array<String>> = scope.pins;
		final gen: String = scope.gen;
		// the private engine renders the cuts, through every `hxq` this run starts
		Sys.putEnv('APQ_BIN', job.bins.apq);

		final cores: Int = lease.unleased(Os.cpus().length);
		final names: Array<String> = [ for (i in 0...mutants.length) '$TRACK_PREFIX${i + 1}' ];
		final cuts: Map<String, ArmCut> = [ for (i => name in names) name => MutantOperators.cutOf(mutants[i]) ];
		final arm: ArmJob = {
			repo: job.repo,
			registry: Path.join([job.repo, ArmRegistry.DIRECTORY]),
			names: names,
			apq: job.bins.apq,
			test: job.bins.test,
			jobs: job.jobs,
			fast: true,
			keep: job.keep,
			checkApply: false,
			applyOnly: false,
			base: job.tip
		};
		final selectors: Map<String, String> = [ for (i => name in names) {
			final mutant: Mutant = mutants[i];
			if (pins.exists(memberOf(mutant))) name => AutoKillerReader.selectorOf(mutant.address.type, mutant.address.member);
		} ];
		final targets: Null<Map<String, ArmTarget>> = MutationArm.render(arm, cuts, gen, job.workroot, cores, selectors);
		if (targets == null) return Left('the cuts did not render');
		final rendered: Array<String> = MutationArm.splitRendered(names, cuts, targets).rendered;
		final plan: SchemaPlan = MutationArm.schemaPlan(job.repo, rendered, targets, gen, job.workroot);
		final rows: Map<String, Int> = [ for (i => name in plan.candidates) name => i + 1 ];
		final identities: Map<String, Int> = addIdentities(plan, targets, gen, job.workroot);
		final dir: String = Path.join([job.workroot, 'schema']);
		MutationArm.savePlan(dir, plan);
		final building: Float = Sys.time();
		job.phases.push({ name: 'render', seconds: building - scope.started, held: (building - scope.started) * cores });
		final built: ComposedBuild = MutationSchemaBuild.build(job.repo, dir, job.tip, lease.build);
		final compiling: Float = Sys.time() - building;
		job.phases.push({ name: 'build', seconds: compiling, held: compiling });
		if (!built.ready) return Left('the composed build failed: see $dir');
		final output: String = File.getContent(Path.join([dir, 'test.js']));
		final ids: Map<String, Int> = MutationSchemaBuild.copiesOf(File.getContent(Path.join([dir, 'map'])));
		final tracks: Array<AutoTrack> = [ for (i => name in names) {
			final mutant: Mutant = mutants[i];
			final target: Null<ArmTarget> = targets[name];
			final identity: Null<Int> = identities['${target?.file}\t${target?.selector}'];
			final id: Null<Int> = ids[name];
			{
				name: name,
				mutant: mutant,
				copy: id,
				range: scope.range.contains(mutant),
				decided: unrun(mutant, target, copyIn(id, rows[name], identity, built.losses), identity, output),
				proofs: []
			};
		} ];
		final lines: Array<String> = placeTracks(job.workroot, dir, tracks, scope.place, pins);
		final checked: Null<CheckOutcome> = lines.length == 0 ? null : check(job, dir, lines, tracks, lease);
		return Right(outcomesOf(tracks, checked?.verdicts ?? [], proofs));
	}

	/** The job's tip checked out in its work directory, where its cuts are rendered, or why it is not. */
	public static function checkout(job: AutoJob): Either<String, String> {
		final tree: String = Path.join([job.workroot, 'gen']);
		final added: Result = cmd('git -C ${job.repo} worktree add --detach --quiet $tree ${job.tip}').run();
		return added.ok ? Right(tree) : Left('scratch worktree failed: ${MutationSlot.oneLine(added.err + added.failure)}');
	}

	/** The plan of the job's range, its reach map, then the run. */
	private static function planned(job: AutoJob, started: Float): Int {
		final listing: Result = cmd('node ${job.bins.test} --list-pins').at(job.repo).run();
		if (!listing.ok) return refuse('cannot list compiled control pins: ${MutationSlot.oneLine(listing.err + listing.failure)}');
		final byName: Map<String, Array<String>> = MutationArm.autoPins(listing.out);
		final pins: Map<String, Array<String>> = [];
		final controls: Array<AutoKiller> = [];
		for (name => fixtures in byName) {
			final target: Null<AutoKiller> = try AutoKillerReader.parse(name) catch (exception: Exception) null;
			if (target == null) return refuse('malformed automatic killer "$name" in the compiled pin listing');
			controls.push(target);
			pins['${target.type}.${target.member}'] = fixtures;
		}
		final plan: MutantPlan = switch MutantOperators.planOf(job.repo, job.repo, job.base, job.tip, controls) {
			case Left(why): return refuse(why);
			case Right(made): made;
		};
		final planning: Float = Sys.time() - started;
		job.phases.push({ name: 'plan', seconds: planning, held: planning });
		final count: Int = plan.mutants.length + plan.controlMutants.length;
		final found: String = 'auto-mutants of ${job.range}: $count mutant(s), ${plan.unmapped.length} member(s) unmapped';
		Sys.println(found);
		if (count == 0) {
			final missing: Array<String> = unprovedPins(pins, []);
			for (line in missing) Sys.println(line);
			MutationResume.saveSummary(job.resumeOptions?.result, { plan: found, unproved: missing[0] });
			return missing.length == 0 ? 0 : 1;
		}
		final lease: MutationLease = MutationLease.ofEnvironment(job.repo);
		final kept: Null<RecordOptions> = job.record;
		final recheck: Null<MutantRecheck> = kept == null || !kept.recheck
			? null : MutantRecheck.since(job.repo, job.base, job.tip, kept.file, plan.mutants);
		final reach: Map<String, MemberReach> = [];
		if (recheck == null && plan.mutants.length > 0) {
			final map: Null<String> = reachMap(job, lease);
			if (map == null) return refuse('no reach map of ${job.tip} against ${job.base}');
			for (member => reached in MutationReach.readMap(map)) reach[member] = reached;
		}
		return execute(job, plan, recheck?.placeOf ?? (mutant -> placeOf(reach[memberOf(mutant)])), pins, lease, recheck);
	}

	private static function execute(
		job: AutoJob, planned: MutantPlan, place: Mutant -> AutoPlace, pins: Map<String, Array<String>>, lease: MutationLease,
		recheck: Null<MutantRecheck>
	): Int {
		final started: Float = Sys.time();
		final gen: String = switch checkout(job) {
			case Left(why): return refuse(why);
			case Right(tree): tree;
		};
		final ledger: Array<MutantEntry> = MutantLedger.read(gen);
		final registry: String = Path.join([gen, ArmRegistry.DIRECTORY]);
		final armed: Map<String, Array<String>> = armsByMember(FileSystem.exists(registry) ? ArmRegistry.read(registry) : []);
		final standing: Array<AutoOutcome> = recheck == null ? [] : recheck.standing(planned.mutants, ledger, pins.exists);
		final stood: Array<Mutant> = standing.map(end -> end.mutant);
		final mutants: Array<Mutant> = planned.mutants.concat(planned.controlMutants).filter(mutant -> !stood.contains(mutant));
		if (recheck != null)
			Sys.println('rechecked: ${mutants.length} mutant(s), ${standing.length} verdict(s) of ${recheck.record.tip} stand');
		final proofs: Array<AutoOutcome> = [];
		final ran: Either<String, Array<AutoOutcome>> = mutants.length == 0
			? Right([])
			: submitted(job, {
				range: planned.mutants,
				mutants: mutants,
				place: place,
				pins: pins,
				gen: gen,
				started: started
			}, lease, proofs);
		// the record keeps the ends of the tip alone: a recheck asks the base again, whose verdicts the store holds
		final ends: Array<AutoOutcome> = standing.concat( switch ran {
			case Left(why): return refuse(why);
			case Right(made): made;
		});
		final settled: Array<AutoOutcome> = MutationBase.settle(job, ends, ledger, planned.controlMutants, lease);
		final report: AutoReport = report(settled.map(leftToArm.bind(_, armed)), ledger, job.phases, planned.controlMutants, pins, proofs);
		for (line in report.lines) Sys.println(line);
		MutationResume.saveSummary(job.resumeOptions?.result, report.summary);
		final kept: Null<RecordOptions> = job.record;
		if (kept != null) MutantRecheck.save(kept.file, {
			base: job.base,
			tip: recheck?.record.tip ?? job.tip,
			mutants: recheck?.record.mutants
			?? [ for (end in ends) if (planned.mutants.contains(end.mutant)) MutantRecheck.recorded(end, place(end.mutant)) ],
			lastTip: job.tip,
			open: report.open
		});
		return report.status;
	}

	private static function check(
		job: AutoJob, dir: String, lines: Array<String>, tracks: Array<AutoTrack>, lease: MutationLease
	): CheckOutcome {
		final manifest: String = Path.join([job.workroot, 'manifest']);
		File.saveContent(manifest, lines.map(line -> '$line\n').join(''));
		final checking: Float = Sys.time();
		final resume: Null<MutationResume> = MutationResume.forTree(job.repo, job.tip, job.resumeOptions?.store);
		var verdictPath: Null<MutationCheck.TrackRow -> Null<String>> = null;
		if (resume != null) {
			final store: MutationResume = resume;
			final mutants: Map<String, Mutant> = [];
			for (track in tracks) {
				mutants[track.name] = track.mutant;
				for (proof in track.proofs) mutants[proof.name] = track.mutant;
			}
			verdictPath = row -> store.pathFor(mutants[row.name] ?? throw new Exception('unknown automatic track'), row);
		}
		final checked: CheckOutcome = MutationCheck.check({
			repo: job.repo,
			manifest: manifest,
			jobs: job.jobs ?? lease.jobs(),
			lease: lease.slot,
			keep: job.keep,
			buildOnly: false,
			killerFirst: true,
			schema: dir,
			fixtureEvidence: true,
			verdictPath: verdictPath,
			verdictProgress: job.resumeOptions?.progress,
			verdictResult: job.resumeOptions?.result,
			classTimes: MutationReach.recordedTimes(job.repo, job.tip),
			base: job.tip
		}, job.slotExecutable);
		final seconds: Float = Sys.time() - checking;
		job.phases.push({ name: 'runs', seconds: seconds, held: lease.held(seconds, checked.slots, checked.ran) });
		return checked;
	}

	/**
	 * An identity row in `plan` for every member a candidate mutates: a copy of the member as it stands, the reference its
	 * mutants' compiled copies are compared with. Answers each identity id by `<file>\t<selector>`.
	 */
	private static function addIdentities(
		plan: SchemaPlan, targets: Map<String, ArmTarget>, gen: String, workroot: String
	): Map<String, Int> {
		final originals: String = Path.join([workroot, 'original']);
		FileSystem.createDirectory(originals);
		final copies: Map<String, String> = [];
		final ids: Map<String, Int> = [];
		for (name in plan.candidates) {
			final t: Null<ArmTarget> = targets[name];
			if (t == null || ids.exists('${t.file}\t${t.selector}')) continue;
			final copy: String = copies[t.file] ?? Path.join([originals, '${copies.count()}.hx']);
			if (!copies.exists(t.file)) File.copy(Path.join([gen, t.file]), copy);
			copies[t.file] = copy;
			final id: Int = plan.rows.length + 1;
			plan.rows.push(['$id', t.file, t.selector, copy].join('\t'));
			plan.names.push('$id $IDENTITY_PREFIX$id');
			ids['${t.file}\t${t.selector}'] = id;
		}
		return ids;
	}

	private static function outcome(mutant: Mutant, verdict: String, detail: String): AutoOutcome {
		return {
			member: memberOf(mutant),
			mutant: mutant,
			verdict: verdict,
			detail: detail
		};
	}

	private static function tallyOf(counts: Map<String, Int>): String {
		final known: Array<String> = [
			KILLED,
			MutationSlot.HUNG,
			SURVIVED,
			ACCEPTED,
			OLD_SURVIVOR,
			EQUIVALENT,
			NOT_COMPILED,
			BY_ARM,
			NOT_RUN
		];
		var errors: Int = 0;
		for (verdict => n in counts) if (!known.contains(verdict)) errors += n;
		final hung: Int = counts[MutationSlot.HUNG] ?? 0;
		final old: Int = counts[OLD_SURVIVOR] ?? 0;
		final note: String = old == 0 ? '' : ', $old old survivor(s) the base has too';
		return '${(counts[KILLED] ?? 0) + hung} killed ($hung hung), ${counts[SURVIVED] ?? 0} survived, ${counts[ACCEPTED] ?? 0}'
			+ ' accepted, ${counts[EQUIVALENT] ?? 0} equivalent, ${counts[NOT_COMPILED] ?? 0} not compiled, ${counts[BY_ARM] ?? 0}'
			+ ' left to an arm, ${counts[NOT_RUN] ?? 0} unchecked, $errors error$note';
	}

	private static function fails(verdict: String): Bool {
		return ![
			KILLED,
			MutationSlot.HUNG,
			ACCEPTED,
			OLD_SURVIVOR,
			EQUIVALENT,
			NOT_COMPILED,
			BY_ARM
		].contains(verdict);
	}

	private static function release(job: AutoJob, dirs: TmpLifecycle, status: Int): Void {
		for (root in [job.workroot, MutationBase.workrootOf(job)]) for (tree in ['schema/tree', 'gen'])
			cmd('git -C ${job.repo} worktree remove --force ${Path.join([root, tree])}').run();
		cmd('git -C ${job.repo} worktree prune').run();
		if (!job.keep && status == 0) {
			final refused: Null<String> = dirs.discard(job.workroot, job.repo);
			if (refused != null) Sys.stderr().writeString('dev mutation-arm --auto: $refused\n');
			return;
		}
		if (job.keep) dirs.markKeep(job.workroot);
		Sys.stderr().writeString('dev mutation-arm --auto: work files kept in ${job.workroot}\n');
	}

	private static function refuse(why: String): Int {
		Sys.stderr().writeString('dev mutation-arm --auto: $why\n');
		return 2;
	}

	private static function placeTracks(
		workroot: String, dir: String, tracks: Array<AutoTrack>, place: Mutant -> AutoPlace, pins: Map<String, Array<String>>
	): Array<String> {
		final lines: Array<String> = [];
		final proofCopies: Array<String> = [];
		final proofNames: Array<String> = [];
		for (track in tracks) if (track.decided == null) {
			final id: Null<Int> = track.copy;
			final member: String = memberOf(track.mutant);
			final patch: String = Path.join([workroot, '${track.name}.patch']);
			final fixtures: Array<String> = pins[member] ?? [];
			for (i => fixture in fixtures) {
				final name: String = '${track.name}.proof.$i';
				// A proof has no killer-first phase or fallback. Its only filter selects the pinned fixture.
				lines.push(manifestLine(name, patch, ShardFilter.exactTest(fixture), ''));
				proofCopies.push('$name $id');
				proofNames.push(name);
				track.proofs.push({ name: name, fixture: fixture });
			}
			if (!track.range) continue;
			switch place(track.mutant) {
				case Track(filter, killers):
					lines.push(manifestLine(track.name, patch, filter, killers));
				case Unreached:
					track.decided = outcome(track.mutant, SURVIVED, 'no test reaches its member');
				case Unrun(why):
					track.decided = outcome(track.mutant, NOT_RUN, why);
			}
		}
		// Independent proof tracks switch the same compiled copy as their range track.
		if (proofNames.length > 0) for (file => entries in ['map' => proofCopies, 'candidates' => proofNames]) {
			final path: String = Path.join([dir, file]);
			File.saveContent(path, File.getContent(path) + entries.join('\n') + '\n');
		}
		return lines;
	}

	private static function outcomesOf(
		tracks: Array<AutoTrack>, verdicts: Map<String, TrackVerdict>, proofs: Array<AutoOutcome>
	): Array<AutoOutcome> {
		return [ for (track in tracks) {
			final mutant: Mutant = track.mutant;
			final isolated: Array<AutoOutcome> = track.proofs.map(proof -> tracked(mutant, verdicts[proof.name], proof.fixture));
			for (proof in isolated) proofs.push(proof);
			// Count a control-only mutant once, preferring a completed kill.
			final single: Null<AutoOutcome> = track.range ? null : isolated.find(o -> o.verdict == KILLED) ?? isolated[0];
			track.decided ?? single ?? tracked(mutant, verdicts[track.name]);
		} ];
	}

	/**
	 * What the totals line says of the mutants nothing ran though their cuts may compile: the members that still need a
	 * declared arm, and, when they are most of `outcomes`, that the row's reading rests on arms; empty for none.
	 */
	private static function uncheckedNote(outcomes: Array<AutoOutcome>, controls: Null<Array<Mutant>>): String {
		final open: Array<String> = [];
		for (o in outcomes) if (o.verdict == NOT_RUN && !(controls ?? []).contains(o.mutant)) open.pushUnique(o.member);
		final lost: Int = outcomes.count(o -> o.verdict == NOT_RUN || o.verdict == BY_ARM);
		return (lost * 2 > outcomes.length ? '; MOST DID NOT RUN' : '')
			+ (open.length == 0 ? '' : '; needs a declared arm: ${open.join(', ')}');
	}

}
