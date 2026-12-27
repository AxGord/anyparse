package dev;

import anyparse.util.Compare;
import dev.ShardPlan.ClassWeight;

using anyparse.util.Strings;
using StringTools;
using anyparse.util.Groups;

/** What the order of one killer-first run is made from. */
typedef KillerFacts = {

	/** What each class of the suite took when it last ran, by class name; a class it does not name is unknown. */
	final times: Map<String, ClassWeight>;

	/** The fixture an earlier run of the same mutant ended at, empty when none is known. */
	final first: String;

	/** The classes that can end no run, since they were not seen green without a mutant. */
	final last: Array<String>;

}

/** A class of a killer-first run: its fixtures there, and what places it. */
private typedef RankedClass = {
	final fixtures: Array<String>;
	final place: Int;
	final cost: Float;
	final at: Int;
}

/**
 * The one answer to "in which order does a generated mutant's killer-first run take its reached fixtures, and which of them
 * stand before its first red one". Classes are ordered, never the tests of one: a test that leans on what an earlier test of its
 * class left behind finds it. The order moves only the moment a run ends, since a mutant nothing catches still runs every
 * fixture.
 */
@:nullSafety(Strict) final class KillerOrder {

	/** The class of the fixture `<fq.Class>.<method>`. */
	public static inline function classOf(fixture: String): String {
		return fixture.lastSplit('.')?.before ?? fixture;
	}

	/**
	 * The fixtures `killers` (comma-separated) class by class: the class of `facts.first`, then the cheapest class by what its
	 * named tests take at its mean, then those of unknown cost, and at the end `facts.last`.
	 */
	public static function of(killers: String, facts: KillerFacts): Array<String> {
		final byClass: Map<String, Array<String>> = [];
		final classes: Array<String> = [];
		for (raw in killers.split(',')) if (raw.trim() != '') {
			final fixture: String = raw.trim();
			final cls: String = classOf(fixture);
			classes.pushUnique(cls);
			byClass.push(cls, fixture);
		}
		final leading: String = classOf(facts.first);
		final ranked: Array<RankedClass> = [ for (i => cls in classes) {
			final fixtures: Array<String> = byClass[cls] ?? [];
			{
				fixtures: fixtures,
				place: if (facts.last.contains(cls)) 2 else if (cls == leading) 0 else 1,
				cost: costOf(facts.times[cls], fixtures.length),
				at: i
			};
		} ];
		ranked.sort(Compare.asc((c: RankedClass) -> c.place, c -> c.cost, c -> c.at));
		return [ for (entry in ranked) for (fixture in entry.fixtures) fixture ];
	}

	/** The fixtures of `ordered` up to the last one of the class of `red`: all that had run when a run in that order ended at it. */
	public static function through(ordered: Array<String>, red: String): Array<String> {
		final cls: String = classOf(red);
		var end: Int = ordered.length;
		for (i => fixture in ordered) if (classOf(fixture) == cls) end = i + 1;
		return ordered.slice(0, end);
	}

	/** What `tests` tests of a class that weighed `weight` take, at the class's mean; past every known cost when it is unknown. */
	private static function costOf(weight: Null<ClassWeight>, tests: Int): Float {
		return weight == null ? Math.POSITIVE_INFINITY : weight.ms / weight.tests * tests;
	}

}
