package anyparse.runtime;

using StringTools;

/**
 * The one answer to "which line ending does a rewritten source take": the ending most of its lines use, LF on a tie.
 * A grammar's writer works on LF text only: `rewrite` normalises the source it reads and restores the ending in what it
 * writes, so an ending is never drift and never part of a comment's or a string's text on the way through.
 */
@:nullSafety(Strict) final class LineEnding {

	public static inline final LF: String = '\n';
	public static inline final CRLF: String = '\r\n';
	public static inline final CR: String = '\r';

	/** The ending of `text`, or null when it holds no line break. A `\r` alone is a break only in a text with no `\n`. */
	public static function of(text: String): Null<String> {
		if (text.indexOf(CR) < 0) return text.indexOf(LF) < 0 ? null : LF;
		final breaks: Int = text.split(LF).length - 1;
		if (breaks == 0) return CR;
		return 2 * (text.split(CRLF).length - 1) > breaks ? CRLF : LF;
	}

	/**
	 * `text` with every line break written as `ending`, the one of the file it goes into. A `\r` alone is a break only
	 * where that file's ending is `\r`: anywhere else it is content, whatever `text` itself looks like.
	 */
	public static function convert(text: String, ending: String): String {
		return fromLf(toLf(text, ending), ending);
	}

	/** `written` in the ending of `source`; as it stands when `source` has none, or mixes several. */
	public static function carry(source: String, written: String): String {
		final ending: Null<String> = of(source);
		return ending == null || convert(source, ending) != source ? written : convert(written, ending);
	}

	/**
	 * What `write` makes of `source`, asked in LF and answered in `stated` — the ending a format config names — or in the
	 * source's own when none is named. Null when `write` answers null.
	 */
	public static function rewrite(source: String, stated: Null<String>, write: (lf: String) -> Null<String>): Null<String> {
		final own: Null<String> = of(source);
		final written: Null<String> = write(toLf(source, own));
		return written == null ? null : fromLf(written, stated ?? own ?? LF);
	}

	/** How a text spliced into `source` is written: in the source's ending, as it stands when `source` has no line break. */
	public static function splicer(source: String): (text: String) -> String {
		final ending: Null<String> = of(source);
		return ending == null ? text -> text : convert.bind(_, ending);
	}

	/** `text` of a file whose ending is `own`, its breaks written as `\n`. */
	private static function toLf(text: String, own: Null<String>): String {
		final lf: String = text.replace(CRLF, LF);
		return own == CR ? lf.replace(CR, LF) : lf;
	}

	/** `lf`, whose breaks are all `\n`, with `ending` in their place. */
	private static function fromLf(lf: String, ending: String): String {
		return ending == LF ? lf : lf.replace(LF, ending);
	}

}
