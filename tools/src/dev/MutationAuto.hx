package dev;

import anyparse.core.PoolLease;
import anyparse.util.Compare;
import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutantOperators.MutantPlan;
import dev.MutationArm.ArmBinaries;
import dev.MutationArm.ArmCut;
import dev.MutationArm.ArmJob;
import dev.MutationArm.ArmTarget;
import dev.MutationArm.SchemaPlan;
import dev.MutationCheck.CheckOutcome;
import dev.MutationCheck.TrackVerdict;
import dev.MutationReach.MemberReach;
import devkit.Cmd.cmd;
import devkit.Result;
import devkit.TmpLifecycle;
import haxe.Exception;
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
}

/** A run's report: its lines and the status it answers. */
typedef AutoReport = { final lines: Array<String>; final status: Int; }

/** One phase of a run: its name, its wall in seconds and the threads it holds while it runs. */
typedef AutoPhase = { final name: String; final seconds: Float; final threads: Int; }

/** One `--auto` run: the repository, the two commits, the work directory and what the run was asked. */
private typedef AutoJob = {
	final repo: String;
	final range: String;
	final base: String;
	final tip: String;
	final workroot: String;
	final bins: ArmBinaries;
	final jobs: Null<String>;
	final keep: Bool;
	final slotExecutable: Null<String>;
	final phases: Array<AutoPhase>;
}

/**
 * `dev mutation-arm --auto <base>..<tip>`: the one answer to "which generated mutants of a commit range do the tests that
 * reach their member kill". The mutants of `MutantOperators.planOf` become arms with no `@:killer`, composed into one build
 * (`MutationSchemaBuild`) beside an identity copy of each mutated member; a mutant whose compiled copy is the identity
 * copy's is equivalent and dropped unrun; the rest run killer-first (`MutationCheck`) on the tests the reach map
 * (`MutationReach`) recorded for their member. A survivor fails the run unless the ledger (`MutantLedger`) accepts its site.
 */
@:nullSafety(Strict) final class MutationAuto {

	public static final KILLED: String = 'KILLED';
	public static final SURVIVED: String = 'SURVIVED';

	/** A survivor the ledger accepts. */
	public static final ACCEPTED: String = 'ACCEPTED';

	/** A mutant whose compiled copy is the unmutated member's: no test can tell it apart. */
	public static final EQUIVALENT: String = 'EQUIVALENT';

	/** A mutant the run could not judge: no copy of it in the composed build, or no record of its member's reach. */
	public static final NOT_RUN: String = 'NOT-RUN';

	/** A submitted mutant the check gave no verdict, as a refused check leaves every track: an error, it fails the run. */
	public static final NO_VERDICT: String = 'NO-VERDICT';

	private static inline final VERDICT_WIDTH: Int = 10;
	private static inline final OPERATOR_WIDTH: Int = 20;
	private static final TRACK_PREFIX: String = 'auto.';
	private static final IDENTITY_PREFIX: String = 'identity.';

	/** Run the generated mutants of `range` and print the report; answers 0, 1 when a survivor or an error stands, 2 on a refusal. */
	public static function run(repo: String, range: String, jobs: Null<String>, keep: Bool, ?slotExecutable: String): Int {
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
			phases: []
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
	public static function report(outcomes: Array<AutoOutcome>, ledger: Array<MutantEntry>, phases: Array<AutoPhase>): AutoReport {
		final lines: Array<String> = [];
		final members: Array<String> = [];
		for (o in outcomes) members.pushUnique(o.member);
		final totals: Map<String, Int> = [];
		var failing: Int = 0;
		for (member in members) {
			final own: Array<AutoOutcome> = outcomes.filter(o -> o.member == member);
			final counts: Map<String, Int> = [];
			final rows: Array<String> = [];
			for (o in own) {
				final verdict: String = o.verdict == SURVIVED && MutantLedger.accepts(ledger, o.mutant.address, o.mutant.mutator)
					? ACCEPTED : o.verdict;
				counts[verdict] = (counts[verdict] ?? 0) + 1;
				totals[verdict] = (totals[verdict] ?? 0) + 1;
				if (fails(verdict)) failing++;
				if (verdict != KILLED && verdict != EQUIVALENT)
					rows.push(
						'  ${verdict.rpad(' ', VERDICT_WIDTH)} ${o.mutant.mutator.rpad(' ', OPERATOR_WIDTH)} line ${o.mutant.line}  '
						+ MutantSite.spell(o.mutant.address)
						+ (o.detail == '' ? '' : '  ${o.detail}')
					);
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
		lines.push('equivalent, dropped unrun: ${shares.join(', ')}');
		lines.push('total: ${outcomes.length} mutant(s), ${tallyOf(totals)}');
		var wall: Float = 0;
		var held: Float = 0;
		for (phase in phases) {
			wall += phase.seconds;
			held += phase.seconds * phase.threads;
		}
		lines.push(
			'wall ${Math.round(wall)}s ('
			+ phases.map(p -> '${p.name} ${Math.round(p.seconds)}s').join(', ')
			+ '), thread-seconds ${Math.round(held)}'
		);
		return { lines: lines, status: failing > 0 ? 1 : 0 };
	}

	/**
	 * The end of a mutant decided before any run, or null when it runs: its cut did not render, the composed build holds no
	 * copy `id` of it, or its copy compiles to the identity copy's JS in `output`.
	 */
	public static function unrun(
		mutant: Mutant, target: Null<ArmTarget>, id: Null<Int>, identity: Null<Int>, output: String
	): Null<AutoOutcome> {
		final failure: Null<String> = target == null ? 'no target' : target.failure;
		return if (failure != null)
			outcome(mutant, MutationArm.APPLY_FAIL, failure)
		else if (id == null)
			outcome(mutant, NOT_RUN, 'no copy of it in the composed build: see its placements')
		else if (identity != null && equivalent(output, id, identity, mutant.address.member))
			outcome(mutant, EQUIVALENT, '')
		else
			null;
	}

	/**
	 * The outcome of a mutant submitted to the check: its verdict, or NO-VERDICT
	 * when the check gave it none, so a refused check never reads as a green run.
	 */
	public static function tracked(mutant: Mutant, ran: Null<TrackVerdict>): AutoOutcome {
		return ran == null ? outcome(mutant, NO_VERDICT, 'the check gave it no verdict') : outcome(mutant, ran.verdict, ran.detail);
	}

	/** The plan of the job's range, its reach map, then the run. */
	private static function planned(job: AutoJob, started: Float): Int {
		final plan: MutantPlan = switch MutantOperators.planOf(job.repo, Path.join([job.repo, 'bin/hxq']), job.base, job.tip) {
			case Left(why): return refuse(why);
			case Right(made): made;
		};
		job.phases.push({ name: 'plan', seconds: Sys.time() - started, threads: 1 });
		Sys.println('auto-mutants of ${job.range}: ${plan.mutants.length} mutant(s), ${plan.unmapped.length} member(s) unmapped');
		if (plan.mutants.length == 0) return 0;
		final reaching: Float = Sys.time();
		final map: Null<String> = MutationReach.recorded(job.repo, job.tip, job.base, null);
		if (map == null) return refuse('no reach map of ${job.tip} against ${job.base}');
		job.phases.push({ name: 'reach', seconds: Sys.time() - reaching, threads: MutationReach.shards() });
		return execute(job, plan.mutants, MutationReach.readMap(map));
	}

	private static function execute(job: AutoJob, mutants: Array<Mutant>, reach: Map<String, MemberReach>): Int {
		final rendering: Float = Sys.time();
		final gen: String = Path.join([job.workroot, 'gen']);
		final added: Result = cmd('git -C ${job.repo} worktree add --detach --quiet $gen ${job.tip}').run();
		if (!added.ok) return refuse('scratch worktree failed: ${MutationSlot.oneLine(added.err + added.failure)}');
		// the private engine renders the cuts, through every `hxq` this run starts
		Sys.putEnv('HXQ_BIN', job.bins.apq);
		Sys.putEnv('APQ_NO_CONFIG_WARN', '1');
		final cores: Int = PoolLease.threads() ?? Os.cpus().length;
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
		final targets: Null<Map<String, ArmTarget>> = MutationArm.render(arm, cuts, gen, job.workroot, cores);
		if (targets == null) return 2;
		final rendered: Array<String> = MutationArm.splitRendered(names, cuts, targets).rendered;
		final ledger: Array<MutantEntry> = MutantLedger.read(gen);
		final plan: SchemaPlan = MutationArm.schemaPlan(job.repo, rendered, targets, gen, job.workroot);
		final identities: Map<String, Int> = addIdentities(plan, targets, gen, job.workroot);
		final dir: String = Path.join([job.workroot, 'schema']);
		MutationArm.savePlan(dir, plan);
		cmd('git -C ${job.repo} worktree remove --force $gen').run();
		cmd('git -C ${job.repo} worktree prune').run();
		job.phases.push({ name: 'render', seconds: Sys.time() - rendering, threads: cores });
		final building: Float = Sys.time();
		final built: Bool = MutationSchemaBuild.run(job.repo, dir, job.tip) == 0
			&& File.getContent(Path.join([dir, 'state'])).trim() == 'ready';
		job.phases.push({ name: 'build', seconds: Sys.time() - building, threads: 1 });
		if (!built) return refuse('the composed build failed: see $dir');
		final output: String = File.getContent(Path.join([dir, 'test.js']));
		final ids: Map<String, Int> = MutationSchemaBuild.copiesOf(File.getContent(Path.join([dir, 'map'])));
		final decided: Map<String, AutoOutcome> = [];
		final lines: Array<String> = [];
		for (i => name in names) {
			final mutant: Mutant = mutants[i];
			final target: Null<ArmTarget> = targets[name];
			final identity: Null<Int> = identities['${target?.file}\t${target?.selector}'];
			final early: Null<AutoOutcome> = unrun(mutant, target, ids[name], identity, output);
			if (early != null)
				decided[name] = early;
			else switch placeOf(reach[memberOf(mutant)]) {
				case Track(filter, killers):
					lines.push(manifestLine(name, Path.join([job.workroot, '$name.patch']), filter, killers));
				case Unreached:
					decided[name] = outcome(mutant, SURVIVED, 'no test reaches its member');
				case Unrun(why):
					decided[name] = outcome(mutant, NOT_RUN, why);
			}
		}
		final checked: Null<CheckOutcome> = lines.length == 0 ? null : check(job, dir, lines);
		final outcomes: Array<AutoOutcome> = [ for (i => name in names) decided[name] ?? tracked(mutants[i], checked?.verdicts[name]) ];
		final report: AutoReport = report(outcomes, ledger, job.phases);
		for (line in report.lines) Sys.println(line);
		return report.status;
	}

	private static function check(job: AutoJob, dir: String, lines: Array<String>): CheckOutcome {
		final manifest: String = Path.join([job.workroot, 'manifest']);
		File.saveContent(manifest, lines.map(line -> '$line\n').join(''));
		final checking: Float = Sys.time();
		final checked: CheckOutcome = MutationCheck.check({
			repo: job.repo,
			manifest: manifest,
			jobs: job.jobs,
			keep: job.keep,
			buildOnly: false,
			killerFirst: true,
			schema: dir,
			base: job.tip
		}, job.slotExecutable);
		job.phases.push({ name: 'runs', seconds: Sys.time() - checking, threads: checked.slots });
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

	private static function memberOf(mutant: Mutant): String {
		return '${mutant.address.type}.${mutant.address.member}';
	}

	private static function tallyOf(counts: Map<String, Int>): String {
		final known: Array<String> = [KILLED, MutationSlot.HUNG, SURVIVED, ACCEPTED, EQUIVALENT, NOT_RUN];
		var errors: Int = 0;
		for (verdict => n in counts) if (!known.contains(verdict)) errors += n;
		final hung: Int = counts[MutationSlot.HUNG] ?? 0;
		return '${(counts[KILLED] ?? 0) + hung} killed ($hung hung), ${counts[SURVIVED] ?? 0} survived, '
			+ '${counts[ACCEPTED] ?? 0} accepted, ${counts[EQUIVALENT] ?? 0} equivalent, ${counts[NOT_RUN] ?? 0} not run, $errors error';
	}

	private static function fails(verdict: String): Bool {
		return ![KILLED, MutationSlot.HUNG, ACCEPTED, EQUIVALENT, NOT_RUN].contains(verdict);
	}

	private static function release(job: AutoJob, dirs: TmpLifecycle, status: Int): Void {
		for (tree in [Path.join([job.workroot, 'schema/tree']), Path.join([job.workroot, 'gen'])])
			cmd('git -C ${job.repo} worktree remove --force $tree').run();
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

}
