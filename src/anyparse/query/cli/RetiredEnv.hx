package anyparse.query.cli;

/**
 * The one answer to "is a retired `HXQ_` environment name still set, and which `APQ_` name replaced it". The user,
 * 2026-10-28, moved every knob of the tools to the `APQ_` prefix with no alias kept; a retired name left in an
 * environment would be silently ignored, so a process that reads one of these knobs refuses to start while the
 * retired spelling is set, an empty value included. `bin/apq` and `dev` warn instead for the names
 * the tools of a tree from before the rename still hand to a tree they drive, and take such a
 * value while its `APQ_` spelling is unset (`handOver`), until the stub that retires `hxq` lands.
 */
@:nullSafety(Strict) final class RetiredEnv {

	/** The prefix the names carried before the rename. */
	public static final RETIRED_PREFIX: String = 'HXQ_';

	/** The prefix that replaced it. */
	public static final PREFIX: String = 'APQ_';

	/** The knobs the engine reads itself; the launcher's own are refused by `bin/apq`. */
	public static final ENGINE: Array<String> = ['PROGRESS', 'NO_PROGRESS', 'SOURCE_MAX_LINES'];

	/** The refusal for the first of `knobs` whose retired name `lookup` finds set, or null when none is. */
	public static function refusal(knobs: Array<String>, lookup: String -> Null<String>): Null<String> {
		for (knob in knobs) if (lookup(RETIRED_PREFIX + knob) != null)
			return '$RETIRED_PREFIX$knob is no longer read; set $PREFIX$knob instead';
		return null;
	}

	/**
	 * The warning for each of `knobs` whose retired name `lookup` finds set, naming its replacement; when the replacement is
	 * unset, `adopt` gets the retired value under the new name. The bridge the tools of a tree from before the rename need
	 * while they still pin an engine through the old name; the stub that retires `hxq` turns it into a refusal.
	 */
	public static function handOver(knobs: Array<String>, lookup: String -> Null<String>, adopt: (String, String) -> Void): Array<String> {
		final warnings: Array<String> = [];
		for (knob in knobs) {
			final value: Null<String> = lookup(RETIRED_PREFIX + knob);
			if (value == null) continue;
			warnings.push('$RETIRED_PREFIX$knob is retired; set $PREFIX$knob instead');
			if (lookup(PREFIX + knob) == null) adopt(PREFIX + knob, value);
		}
		return warnings;
	}

}
