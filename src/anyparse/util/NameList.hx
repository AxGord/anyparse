package anyparse.util;

/**
 * The one answer to "how does a message name a list too long to print": the first few names and how many more there are.
 * This package imports nothing from `anyparse.*`, and it holds no state.
 */
@:nullSafety(Strict) final class NameList {

	/** The first `limit` of `names` joined by commas, then ` (+N more)` when any are left out. */
	public static function firstFew(names: Array<String>, limit: Int): String {
		final more: Int = names.length - limit;
		return names.slice(0, limit).join(', ') + (more > 0 ? ' (+$more more)' : '');
	}

}
