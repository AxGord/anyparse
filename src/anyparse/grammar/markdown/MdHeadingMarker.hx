package anyparse.grammar.markdown;

/** The opening `#` run of an ATX heading: at most six, and set off from the text, so `#x` opens none. */
@:re('#{1,6}(?=[ \\t]|(?:\\r\\n?|\\n|(?![\\s\\S])))') @:rawString @:nullSafety(Strict)
abstract MdHeadingMarker(String) from String to String {

	/** The heading's level, 1 to 6. */
	public var level(get, never): Int;

	private inline function get_level(): Int {
		return this.length;
	}

}
