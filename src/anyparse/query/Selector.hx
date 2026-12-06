package anyparse.query;

import anyparse.query.Pattern.KindEquivalence;
import haxe.Exception;

using anyparse.util.Strings;

/**
 * One segment of a parsed `--select` path: the node `kind` to match, an optional `name` filter, and
 * `descendant` (`A > B` direct child vs `A >> B` any-depth). A selector is the ordered list of these segments.
 */
@:nullSafety(Strict) final class SelectorSegment {

	public final kind: String;
	public final name: Null<String>;

	/**
	 * Relation of this segment to the PREVIOUS match: `false` — a direct
	 * child (`A > B`), `true` — any-depth descendant (`A >> B`). Meaningless
	 * on the first segment (which matches at any depth from the root).
	 */
	public final descendant: Bool;

	public function new(kind: String, name: Null<String>, descendant: Bool = false) {
		this.kind = kind;
		this.name = name;
		this.descendant = descendant;
	}

	/**
	 * Does `node` match this segment? `equiv` (when non-null) widens the
	 * kind test through the grammar's kind-equivalence relation, so a
	 * `--select ClassDecl` matches the `final class` inner `ClassForm` and
	 * `--select FnMember` matches a `final function`'s `FinalModifiedMember`
	 * (see `GrammarPlugin.selectKindEquivalence`). A null `equiv` keeps the
	 * exact-kind behaviour, so the matcher stays usable without a plugin
	 * (synthetic-tree callers / tests).
	 */
	public function matches(node: QueryNode, ?equiv: KindEquivalence): Bool {
		final kindMatch: Bool = equiv == null ? node.kind == kind : equiv.equivalent(node.kind, kind);
		return kindMatch && (name == null || node.name == name);
	}

}

/**
 * Parsed `--select` path expression.
 *
 * V2 grammar (see `docs/cli-query-tool.md`):
 *
 *  - `kind`             — match any node with this kind
 *  - `kind:name`        — match a node of this kind by its literal name
 *  - `kind="name"`      — match a quoted name, including literal path separators
 *  - `kind name`        — space is an accepted alias for the `:`
 *  - `A > B`            — `B` is a direct child of `A`
 *  - `A >> B`           — `B` is any-depth descendant of `A`
 *
 * The selector is a non-empty sequence of segments separated by `>`
 * (direct child) or `>>` (descendant). The first segment matches at any
 * depth from the root; each later segment matches relative to the
 * previous match per its separator.
 *
 * Whitespace around separators is permitted and discarded by the parser.
 */
@:nullSafety(Strict) final class Selector {

	public static inline final QUOTED_NAME_HINT: String = 'use Kind="value" for a name containing >';

	public final segments: Array<SelectorSegment>;

	public function new(segments: Array<SelectorSegment>) {
		this.segments = segments;
	}

	/**
	 * Parse a selector string. Throws on malformed input — the CLI
	 * catches the exception and prints a user-facing error.
	 */
	public static function parse(source: String): Selector {
		final segments: Array<SelectorSegment> = [];
		final quoted: EReg = ~/^[ \t\r\n]*([^:=> \t\r\n]+)="/;
		var start: Int = 0;
		var descendant: Bool = false;
		while (true) {
			final separator: Int = source.indexOf('>', start);
			var end: Int = separator < 0 ? source.length : separator;
			final prefix: String = source.substring(start, end);
			if (quoted.match(prefix)) {
				final open: Int = start + quoted.matchedPos().len - 1;
				final close: Int = source.quotedEnd(open);
				if (close == open) throw new Exception('selector: unterminated quoted name in "$source"');
				final name: String = decodeName(source.substring(open + 1, close - 1));
				segments.push(new SelectorSegment(quoted.matched(1), name, descendant));
				end = afterQuotedName(source, close);
			} else {
				final segment: String = trim(prefix);
				if (segment == '') throw new Exception('selector: empty segment in "$source"; $QUOTED_NAME_HINT');
				segments.push(parseSegment(segment, descendant));
			}
			if (end == source.length) break;
			descendant = end + 1 < source.length && source.fastCodeAt(end + 1) == '>'.code;
			start = end + (descendant ? 2 : 1);
		}
		return new Selector(segments);
	}

	private static function parseSegment(s: String, descendant: Bool): SelectorSegment {
		final colon: Int = s.indexOf(':');
		if (colon >= 0) {
			final kind: String = trim(s.substr(0, colon));
			final name: String = trim(s.substr(colon + 1));
			if (kind == '') throw 'selector: missing kind in "$s"';
			if (name == '') throw new Exception('selector: missing name after colon in "$s"; $QUOTED_NAME_HINT');
			return new SelectorSegment(kind, name, descendant);
		}
		// No colon: accept `Kind name` as equivalent to `Kind:name`.
		// Kind and name are single identifiers, so the first interior
		// whitespace run is an unambiguous kind/name separator — this
		// makes the natural `--select 'FnMember paramBody'` work.
		final ws: Int = firstWs(s);
		if (ws < 0) return new SelectorSegment(s, null, descendant);
		final name: String = trim(s.substr(ws + 1));
		return new SelectorSegment(s.substr(0, ws), name == '' ? null : name, descendant);
	}

	private static function firstWs(s: String): Int {
		for (i in 0...s.length) if (SourceText.isSpace(s.fastCodeAt(i))) return i;
		return -1;
	}

	private static function trim(s: String): String {
		var start: Int = 0;
		var end: Int = s.length;
		while (start < end && SourceText.isSpace(s.fastCodeAt(start))) start++;
		while (end > start && SourceText.isSpace(s.fastCodeAt(end - 1))) end--;
		return s.substring(start, end);
	}

	/** The separator following a quoted name, after any surrounding whitespace. */
	private static function afterQuotedName(source: String, end: Int): Int {
		var i: Int = end;
		while (i < source.length && SourceText.isSpace(source.fastCodeAt(i))) i++;
		if (i < source.length && source.fastCodeAt(i) != '>'.code)
			throw new Exception('selector: expected a combinator after the quoted name in "$source"');
		return i;
	}

	/** Decode selector escapes in one pass so an escaped backslash protects the next character. */
	private static function decodeName(raw: String): String {
		return ~/\\(["\\nrt])/g.map(
			raw, escape -> switch escape.matched(1) {
				case 'n': '\n';
				case 'r': '\r';
				case 't': '\t';
				case literal: literal;
			}
		);
	}

}
