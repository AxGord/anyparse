package anyparse.query.cli;

/**
 * The one answer to "is a retired `HXQ_` environment name still set, and which `APQ_` name replaced it". The user,
 * 2026-10-28, moved every knob of the tools to the `APQ_` prefix with no alias kept; a retired name left in an
 * environment would be silently ignored, so a process that reads one of these knobs refuses to start while the
 * retired spelling is set, an empty value included. `bin/apq` refuses its own knobs the same way.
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

}
