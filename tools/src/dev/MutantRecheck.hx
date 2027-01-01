package dev;

import anyparse.grammar.json.JsonFormat;
import dev.MutantLedger.MutantEntry;
import dev.MutantOperators.Mutant;
import dev.MutationAuto.AutoOutcome;
import dev.MutationAuto.AutoPlace;
import devkit.Cmd.cmd;
import devkit.Result;
import haxe.Exception;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using Lambda;
using anyparse.util.Groups;

/** What a run read of one generated mutant: the cut it names, its verdict, the red fixtures of a kill and the filter it ran under. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef RecordedMutant = {
	final site: String;
	final mutator: String;
	final find: String;
	final replace: String;
	final verdict: String;
	final detail: String;
	final fixtures: Array<String>;
	final filter: String;
}

/** The newest whole run over a slice's range, with the rows the last run over it (whole or a recheck) left open. */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef MutantRunRecord = {

	final base: String;
	final tip: String;
	final mutants: Array<RecordedMutant>;

	/** The commit of the last run. */
	final lastTip: String;

	/** What failed the last run: a row per mutant or pin that still needs a test, an arm or an acceptance. */
	final open: Array<String>;

}

@:build(anyparse.macro.Build.buildParser(dev.MutantRecheck.MutantRunRecord))
@:nullSafety(Strict) private class RunRecordParser {}

@:build(anyparse.macro.Build.buildWriter(dev.MutantRecheck.MutantRunRecord, anyparse.format.WriteOptions))
@:nullSafety(Strict) private class RunRecordWriter {}

/** Where a run keeps its record, and whether it may stand on the whole run the record already holds. */
typedef RecordOptions = { final file: String; final recheck: Bool; }

/**
 * The one answer to "which generated mutants of a slice can a change of its tests alone move": the rest keep the verdict of the
 * whole run recorded before the change. It answers only for a commit that differs from the recorded one in test classes, arms
 * and acceptances, so the sites and the compiled code are the recorded ones. What it lets stand is advice to the slice's
 * author; the gate's own row never takes it.
 */
@:nullSafety(Strict) final class MutantRecheck {

	/** The record a slice gate keeps in its logs. */
	public static final FILE: String = 'mutants-run.json';

	/** The filter of a track that runs every class. */
	private static final WHOLE: String = 'ALL';

	/** The record the run stands on. */
	public final record: MutantRunRecord;

	private final _prior: Map<String, RecordedMutant>;

	/** The test classes that differ from the recorded run's. */
	private final _changed: Array<String>;

	public function new(record: MutantRunRecord, changed: Array<String>) {
		this.record = record;
		_changed = changed;
		_prior = [ for (mutant in record.mutants) keyOf(mutant.site, mutant.mutator, mutant.find, mutant.replace) => mutant ];
	}

	/** The ends of those of `mutants` that need no run; a mutant of a member `pinned` names always runs, for its fixture's proof. */
	public function standing(mutants: Array<Mutant>, ledger: Array<MutantEntry>, pinned: String -> Bool): Array<AutoOutcome> {
		return [ for (mutant in mutants) {
			final prior: Null<RecordedMutant> = priorOf(mutant);
			final member: String = MutationAuto.memberOf(mutant);
			if (prior != null && !pinned(member) && stands(prior, MutantLedger.accepts(ledger, mutant.address, mutant.mutator))) {
				member: member,
				mutant: mutant,
				verdict: prior.verdict,
				detail: prior.detail,
				failedFixtures: prior.fixtures
			};
		} ];
	}

	/**
	 * Where a mutant that runs again goes: a survivor to the changed classes alone, since it outlived the others, and any other to
	 * the classes it ran under as well.
	 */
	public function placeOf(mutant: Mutant): AutoPlace {
		final prior: Null<RecordedMutant> = priorOf(mutant);
		if (prior == null) return Unrun('the recorded run does not name it');
		final outlived: Bool = prior.verdict == MutationAuto.SURVIVED && _changed.length > 0;
		final classes: Array<String> = outlived || prior.filter == '' ? [] : prior.filter.split(',');
		classes.pushAllUnique(_changed);
		return classes.length == 0 ? Unreached : Track(classes.contains(WHOLE) ? WHOLE : classes.join(','), '');
	}

	/** Whether `prior` is the verdict of its mutant over the changed tests too, `accepted` saying the ledger takes it as a survivor. */
	private function stands(prior: RecordedMutant, accepted: Bool): Bool {
		return switch prior.verdict {
			case MutationAuto.SURVIVED:
				accepted || _changed.length == 0;
			case MutationAuto.KILLED: prior.fixtures.exists(fixture -> !_changed.contains(KillerOrder.classOf(fixture)));
			case MutationSlot.HUNG, MutationAuto.EQUIVALENT, MutationAuto.NOT_COMPILED, MutationAuto.NOT_RUN: true;
			case _: false;
		};
	}

	private function priorOf(mutant: Mutant): Null<RecordedMutant> {
		return _prior[keyOf(MutantSite.spell(mutant.address), mutant.mutator, mutant.find, mutant.replace)];
	}

	/**
	 * The recheck of `mutants`, those of `base`..`tip` in `repo`, over the whole run `file` records, or null when a whole run is
	 * due: nothing is recorded for that base and those mutants, or more than tests, arms and acceptances changed since.
	 */
	public static function since(repo: String, base: String, tip: String, file: String, mutants: Array<Mutant>): Null<MutantRecheck> {
		final record: Null<MutantRunRecord> = read(file);
		if (record == null || record.base != base || record.mutants.length != mutants.length) return null;
		final range: Array<String> = [record.tip, tip];
		final all: Result = cmd('git -C $repo diff --no-renames --name-only $range').run();
		final gone: Result = cmd('git -C $repo diff --no-renames --name-only --diff-filter=D $range').run();
		if (!all.ok || !gone.ok) return null;
		final changed: Null<Array<String>> = changedClasses(linesOf(all), linesOf(gone));
		if (changed == null) return null;
		final recheck: MutantRecheck = new MutantRecheck(record, changed);
		return mutants.exists(mutant -> recheck.priorOf(mutant) == null) ? null : recheck;
	}

	/**
	 * The test classes the changed `paths` hold, or null when one of them can move more than its own class: code, a fixture, a
	 * shared test helper, or a test class that is `gone`, whose kills no run of the remaining tests answers for.
	 */
	public static function changedClasses(paths: Array<String>, gone: Array<String>): Null<Array<String>> {
		final classes: Array<String> = [];
		for (path in paths) if (![MutantLedger.DIRECTORY, ArmRegistry.DIRECTORY].contains(Path.directory(path))) {
			if (!SuiteImpact.isTestClass(path) || gone.contains(path)) return null;
			classes.push(MutationReach.moduleOf(path));
		}
		return classes;
	}

	/** The record at `file`; null when there is none or it does not read. */
	public static function read(file: String): Null<MutantRunRecord> {
		return try FileSystem.exists(file) ? RunRecordParser.parse(File.getContent(file)) : null catch (exception: Exception) null;
	}

	public static function save(file: String, record: MutantRunRecord): Void {
		File.saveContent(file, RunRecordWriter.write(record, JsonFormat.instance.defaultWriteOptions));
	}

	/** `end` as a whole run records it, `place` being where its mutant went. */
	public static function recorded(end: AutoOutcome, place: AutoPlace): RecordedMutant {
		return {
			site: MutantSite.spell(end.mutant.address),
			mutator: end.mutant.mutator,
			find: end.mutant.find,
			replace: end.mutant.replace,
			verdict: end.verdict,
			detail: end.detail,
			fixtures: end.failedFixtures ?? [],
			filter: switch place {
				case Track(filter, _): filter;
				case Unreached, Unrun(_): '';
			}
		};
	}

	private static function linesOf(listing: Result): Array<String> {
		return listing.out.split('\n').filter(line -> line != '');
	}

	private static function keyOf(site: String, mutator: String, find: String, replace: String): String {
		return [site, mutator, find, replace].join('\n\n');
	}

}
