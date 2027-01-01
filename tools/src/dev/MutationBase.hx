package dev;

import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutantOperators.MutantPlan;
import dev.MutationAuto.AutoJob;
import dev.MutationAuto.AutoOutcome;
import dev.MutationReach.MemberReach;
import dev.MutationReach.ReachMap;
import devkit.AutoKiller;
import haxe.Exception;
import haxe.ds.Either;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using StringTools;
using anyparse.util.Groups;

/** What the base says of a mutant that survived at the tip. */
enum BaseAnswer {

	/** The same mutation survives there too, at `line` of the base. */
	Gap(line: Int);

	/** A test of the base kills it there: `by` is the verdict's detail. */
	Caught(by: String);

	/** Nothing of the base speaks for the mutant, and why. */
	Silent(why: String);

}

/** What the recordings of a base hold: the reach of its members, and the tests each of them found red with no mutant active. */
typedef BaseReach = { final members: Map<String, MemberReach>; final red: Array<String>; }

/** What the base's mutants came to: the end of each, and the tests red there with no mutant active (`BaseReach.red`). */
private typedef BaseRun = { final ends: Array<AutoOutcome>; final red: Array<String>; }

/**
 * The one answer to "did the base already leave the mutation that survives at the tip alive": a survivor of `MutationAuto`
 * is paired with the same mutation of the same member at the base commit, by the code it changes and never by its line, and
 * that mutant runs on the base. The base's sources and tests are compiled and run from the base commit, and the tests chosen are
 * those a recording of the base saw reach the member: what the range removed, weakened or cut off from the member still
 * runs there. Only a base mutant no test there kills, or may have killed, makes a gap of the base; anything else, a base that
 * does not build included, leaves the survivor as it was, with the reason in its row.
 */
@:nullSafety(Strict) final class MutationBase {

	/** What holds everything of the base, below the work directory and below the verdict store: no record of a tip is read there. */
	private static final FOLDER: String = 'base';

	private static final MAP_SUFFIX: String = '.tsv';

	/** `ends`, each survivor no record of `ledger` accepts and no pin alone asked for (`controls`) settled by the base. */
	public static function settle(
		job: AutoJob, ends: Array<AutoOutcome>, ledger: Array<MutantEntry>, controls: Array<Mutant>, lease: MutationLease
	): Array<AutoOutcome> {
		final open: Array<AutoOutcome> = ends.filter(o ->
			o.verdict == MutationAuto.SURVIVED
			&& !controls.contains(o.mutant)
			&& !MutantLedger.accepts(ledger, o.mutant.address, o.mutant.mutator)
		);
		if (open.length == 0) return ends;
		final answers: Array<BaseAnswer> = try
			answersOf(job, open.map(o -> o.mutant), lease)
		catch (exception: Exception)
			open.map(_ -> Silent('the base run failed: ${MutationSlot.oneLine(exception.message)}'));
		return ends.map(o -> {
			final at: Int = open.indexOf(o);
			at < 0 ? o : settled(o, answers[at]);
		});
	}

	/** The outcome of the survivor `end` once the base gave `answer`. */
	public static function settled(end: AutoOutcome, answer: BaseAnswer): AutoOutcome {
		final said: String = switch answer {
			case Gap(line): 'the base has the same gap, at its line $line';
			case Caught(by): 'LOST CHECK, the base kills it: $by';
			case Silent(why): why;
		};
		return {
			member: end.member,
			mutant: end.mutant,
			verdict: answer.match(Gap(_)) ? MutationAuto.OLD_SURVIVOR : end.verdict,
			detail: end.detail == '' ? said : '${end.detail}; $said',
			failedFixtures: end.failedFixtures
		};
	}

	/**
	 * The mutants of `base` that make the change `survivor` makes, `tip` and `base` being every mutant of its member at each
	 * commit. Code the member holds several times is told apart by the nodes around it, as far out as the base still has them.
	 * Copies nothing tells apart are all answered, for the base has the gap only when it has it in each; none is when the tip
	 * holds more of them, since one of those is new.
	 */
	public static function counterparts(survivor: Mutant, tip: Array<Mutant>, base: Array<Mutant>): Array<Mutant> {
		final code: String = MutantSite.hash(survivor.code.part);
		final alike: Mutant -> Bool = m ->
			m.mutator == survivor.mutator && m.code.detail == survivor.code.detail && MutantSite.hash(m.code.part) == code;
		var mine: Array<Mutant> = tip.filter(alike);
		var theirs: Array<Mutant> = base.filter(alike);
		for (level => outer in survivor.code.around) {
			final wanted: String = MutantSite.hash(outer);
			// both chains end at the member, so one that matched below this level reaches it too
			final within: Mutant -> Bool = m -> MutantSite.hash(m.code.around[level]) == wanted;
			final narrowed: Array<Mutant> = theirs.filter(within);
			if (narrowed.length == 0) break;
			mine = mine.filter(within);
			theirs = narrowed;
		}
		return mine.length > theirs.length ? [] : theirs;
	}

	/**
	 * The answer of a survivor's `counterparts` by how each ended on the base: the gap is the base's only when all survive. A test
	 * `broken` there, red with no mutant in the recording too, was no check of the base and hides none. Any other test red without the
	 * mutant as well may hide the kill it would have made.
	 */
	public static function answerOf(ends: Array<AutoOutcome>, broken: Array<String>): BaseAnswer {
		if (ends.length == 0) return Silent('the base run gave its counterpart no end');
		for (end in ends) {
			if (end.verdict == MutationAuto.KILLED) return Caught(end.detail);
			if (end.verdict != MutationAuto.SURVIVED)
				return Silent('no verdict of the base: ${end.verdict} there${end.detail == '' ? '' : ', ${end.detail}'}');
			final red: Array<String> = (end.failedFixtures ?? []).filter(test -> !broken.contains(test));
			if (red.length > 0) return Silent('no verdict of the base: red there without the mutant too: ${red.join(', ')}');
		}
		return Gap(ends[0].mutant.line);
	}

	/**
	 * The reach `maps` (the texts of recordings of one base tree) hold of its members. A recording that was cut may miss a test that
	 * reaches a member, so it counts for nothing (`MutationReach.redOf`); one that was red in tests it names may miss those, so they
	 * run for every member. A member reached outside a test takes every class, and one the recording left out keeps the reasons and
	 * loses the tests, so that no run stands for the unrecorded ones.
	 */
	public static function recordedReach(maps: Array<String>): BaseReach {
		final members: Map<String, MemberReach> = [];
		var broken: Null<Array<String>> = null;
		for (text in maps) {
			final red: Null<Array<String>> = MutationReach.redOf(text);
			if (red == null) continue;
			for (member => reach in MutationReach.readMap(text)) members[member] = reachWith(reach, red);
			// a test another recording found green is not broken but unsteady
			broken = (broken ?? red).filter(test -> red.contains(test));
		}
		return { members: members, red: broken ?? [] };
	}

	/** Where the base pass of `job` works. */
	public static function workrootOf(job: AutoJob): String {
		return Path.join([job.workroot, FOLDER]);
	}

	/** Where the records of the base stand below the verdict store of `options`, or null when it names none. */
	public static function storeOf(options: Null<MutationResume.ResumeOptions>): Null<String> {
		final store: String = options?.store ?? '';
		return store == '' ? null : Path.join([store, FOLDER]);
	}

	/** What the base says of each of `survivors`, in their order. */
	private static function answersOf(job: AutoJob, survivors: Array<Mutant>, lease: MutationLease): Array<BaseAnswer> {
		final planning: Float = Sys.time();
		final members: Map<String, AutoKiller> = [
			for (mutant in survivors) MutationAuto.memberOf(mutant) => { type: mutant.address.type, member: mutant.address.member }
		];
		final controls: Array<AutoKiller> = members.array();
		Sys.println('base run: ${survivors.length} survivor(s) of ${controls.length} member(s), looked up on ${job.base}');
		final plans: Array<MutantPlan> = [];
		for (commit in [job.tip, job.base]) switch MutantOperators.planOf(job.repo, job.repo, commit, commit, controls) {
			case Left(why):
				return survivors.map(_ -> Silent('no plan of the base: $why'));
			case Right(made):
				plans.push(made);
		}
		final tip: Map<String, Array<Mutant>> = byMember(plans[0]);
		final base: Map<String, Array<Mutant>> = byMember(plans[1]);
		final found: Array<Array<Mutant>> = survivors.map(m ->
			counterparts(m, tip[MutationAuto.memberOf(m)] ?? [], base[MutationAuto.memberOf(m)] ?? [])
		);
		final seconds: Float = Sys.time() - planning;
		job.phases.push({ name: 'base plan', seconds: seconds, held: seconds });
		final mutants: Array<Mutant> = [];
		for (own in found) mutants.pushAllUnique(own);
		final ran: Either<String, BaseRun> = mutants.length == 0 ? Right({ ends: [], red: [] }) : run(job, mutants, lease);
		return [
			for (i => mutant in survivors)
				if (found[i].length == 0)
					Silent('no counterpart on the base: ${missing(MutationAuto.memberOf(mutant), base, plans[1])}')
				else switch ran {
					case Left(why): Silent('no verdict of the base: $why');
					case Right(made): answerOf(made.ends.filter(end -> found[i].contains(end.mutant)), made.red);
				}
		];
	}

	/** Why `member` has no mutant of the base for a survivor of the tip. */
	private static function missing(member: String, base: Map<String, Array<Mutant>>, plan: MutantPlan): String {
		if (base.exists(member)) return 'the code it changes is new or changed';
		final row: Null<String> = plan.unmapped.find(row -> row.startsWith('$member\t'));
		return row == null ? 'its member has no mutant there' : 'its member is not there as a method: ${row.split('\t')[1]}';
	}

	/** The ends of `mutants`, mutants of the base, run on the base, or why none ran. */
	private static function run(job: AutoJob, mutants: Array<Mutant>, lease: MutationLease): Either<String, BaseRun> {
		final options: Null<MutationResume.ResumeOptions> = job.resumeOptions;
		final kept: Null<String> = storeOf(options);
		final reach: Null<BaseReach> = reachOf(job, mutants.map(MutationAuto.memberOf), kept ?? workrootOf(job), lease);
		if (reach == null) return Left('its reach was not recorded');
		final members: Map<String, MemberReach> = reach.members;

		final base: AutoJob = {
			repo: job.repo,
			range: job.range,
			base: job.tip,
			tip: job.base,
			workroot: workrootOf(job),
			bins: job.bins,
			jobs: job.jobs,
			keep: job.keep,
			slotExecutable: job.slotExecutable,
			resumeOptions: { store: kept, progress: options?.progress },
			phases: []
		};
		final started: Float = Sys.time();
		final ran: Either<String, Array<AutoOutcome>> = switch MutationAuto.checkout(base) {
			case Left(why): Left(why);
			case Right(tree): MutationAuto.submitted(base, {
				range: mutants,
				mutants: mutants,
				place: mutant -> MutationAuto.placeOf(members[MutationAuto.memberOf(mutant)]),
				pins: [],
				gen: tree,
				started: started
			}, lease, []);
		};
		for (phase in base.phases) job.phases.push({ name: 'base ${phase.name}', seconds: phase.seconds, held: phase.held });
		return switch ran {
			case Left(why): Left(why);
			case Right(ends): Right({ ends: ends, red: reach.red });
		};
	}

	/**
	 * The tests of the base that reach each of `members` there, from the recordings kept below `root` for the base's tree, or from
	 * one made now of every member the range changed when those do not hold them all. A recording of the base says the same whatever
	 * the tip became since, which is why an amended slice records nothing again. Null when none could be made.
	 */
	private static function reachOf(job: AutoJob, members: Array<String>, root: String, lease: MutationLease): Null<BaseReach> {
		final tree: Null<String> = MutationReach.treeOf(job.repo, job.base);
		if (tree == null) return null;
		final dir: String = Path.join([root, 'reach', tree]);
		final known: BaseReach = recordedReach(mapsIn(dir));
		if (members.foreach(known.members.exists)) return known;
		final started: Float = Sys.time();
		final map: Null<ReachMap> = MutationReach.recorded(
			job.repo, job.base, job.tip, Path.join([dir, job.tip + MAP_SUFFIX]), MutationResume.signOf(job.resumeOptions)
		);
		if (map == null) return null;
		final seconds: Float = Sys.time() - started;
		job.phases.push({ name: 'base reach', seconds: seconds, held: lease.held(seconds, lease.reaching(), map.ran) });
		return recordedReach(mapsIn(dir));
	}

	/** The texts kept in `dir`. What a recording leaves there beside its map is no whole map, so `recordedReach` reads nothing off it. */
	private static function mapsIn(dir: String): Array<String> {
		return FileSystem.exists(dir) ? FileSystem.readDirectory(dir).map(name -> File.getContent(Path.join([dir, name]))) : [];
	}

	private static function byMember(plan: MutantPlan): Map<String, Array<Mutant>> {
		final found: Map<String, Array<Mutant>> = [];
		for (mutant in plan.controlMutants) found.push(MutationAuto.memberOf(mutant), mutant);
		return found;
	}

	/** `reach` as a recording red in the tests `red` proves it: with their classes, every class, or none. */
	private static function reachWith(reach: MemberReach, red: Array<String>): MemberReach {
		final outside: Array<String> = reach.classes.filter(name -> name.startsWith('('));
		final classes: Array<String> = outside.length > 0 ? outside : reach.classes.copy();
		if (outside.length == 0) classes.pushAllUnique(red.map(KillerOrder.classOf));
		final whole: Bool = reach.unmapped.length == 0;
		return { classes: whole ? classes : [], tests: whole ? reach.tests : [], unmapped: reach.unmapped };
	}

}
