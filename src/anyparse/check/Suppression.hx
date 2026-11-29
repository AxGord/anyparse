package anyparse.check;

import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.SourceComments;
import anyparse.query.SourceText;
import anyparse.runtime.LineIndex;
import anyparse.runtime.Span;

using Lambda;
using StringTools;

/**
 * One suppression directive resolved to a line range and an optional rule
 * filter. `lineFrom`/`lineTo` are 1-indexed inclusive; `rules` is the set of
 * rule-ids the directive silences, or `null` for "all rules". `region`
 * distinguishes the two directive families, which match a finding differently:
 * a `noqa` (`region == false`, a single line) silences a finding whose source
 * span COVERS that line — so a directive on a continuation line of a reflowed
 * statement still lands — while a `CHECKSTYLE:OFF`/`ON` region
 * (`region == true`) silences a finding REPORTED inside it (its start line
 * within the region), the conventional region containment rule.
 */
private typedef Entry = {
	var lineFrom: Int;
	var lineTo: Int;
	var rules: Null<Array<String>>;
	var region: Bool;
}

/** One file's suppression directives plus the line index they were resolved against. */
private typedef FileDirectives = { var index: LineIndex; var entries: Array<Entry>; }

/**
 * What one `noqa` comment says: the rule ids it silences (`null` for every rule) and, when the text is not a
 * well-formed directive, what is wrong with it.
 */
typedef NoqaRead = { final rules: Null<Array<String>>; final malformed: Null<String>; }

/**
 * Applies inline suppression directives (`noqa` lines and `CHECKSTYLE:OFF`/`ON` regions) to a finding set: `apply` returns the violations
 * minus every one silenced by a directive in its own file. A finding whose file source is unavailable, or whose span is null, is kept.
 */
@:nullSafety(Strict)
final class Suppression {

	/** What may open the reason that follows a `noqa` rule list. */
	private static final REASON_SEPARATORS: Array<String> = ['—', '–', '-', ':', '('];

	/**
	 * Return `violations` minus every finding silenced by an inline directive
	 * in its file. `files` supplies each file's source for the comment scan
	 * and for line resolution; a violation whose file is absent from `files`,
	 * or whose span is null, is kept unchanged.
	 */
	public static function apply(
		violations: Array<Violation>, files: Array<{ file: String, source: String }>, lexicalRegions: (String) -> Array<LexRegion>
	): Array<Violation> {
		if (violations.length == 0) return violations;
		final silenced: (Violation) -> Bool = silencer(files, lexicalRegions);
		return violations.filter(v -> !silenced(v));
	}

	/**
	 * Whether an inline directive in its file silences a finding — `apply`'s question one finding at a time, for a check
	 * that must know which of its own findings will be shown (`thread-safety` folds no finding onto a silenced one). A
	 * finding whose file is absent from `files`, or whose span is null, is not silenced.
	 */
	public static function silencer(
		files: Array<{ file: String, source: String }>, lexicalRegions: (String) -> Array<LexRegion>
	): (Violation) -> Bool {
		final sourceByFile: Map<String, String> = [ for (f in files) f.file => f.source ];
		// Scanned LAZILY, per file that actually carries a finding. `Linter.collect` applies
		// this gate once PER CHECK, and the fix paths hand it the whole tree — scanning every
		// source's comments up front there costs one full-tree comment pass per risky rule.
		final scanned: Map<String, FileDirectives> = [];
		return v -> {
			final span: Null<Span> = v.span;
			if (span == null) return false;
			final cached: Null<FileDirectives> = scanned[v.file];
			final directives: FileDirectives = cached ?? directivesOf(sourceByFile[v.file], lexicalRegions(sourceByFile[v.file] ?? ''));
			if (cached == null) scanned[v.file] = directives;
			if (directives.entries.length == 0) return false;
			final index: LineIndex = directives.index;
			final fromLine: Int = index.lineColAt(span.from).line;
			final toLine: Int = index.lineColAt(span.to).line;
			return suppressedInRange(directives.entries, fromLine, toLine, v.rule);
		};
	}

	/**
	 * What a comment body says as a `noqa` directive, or null when it is not one. `noqa` -> all rules; `noqa: a, b` -> only
	 * rules `a`/`b`, optionally followed by a REASON that starts with a separator (`—`, `–`, `-`, `:` or `(`). The keyword
	 * is matched case-insensitively (flake8 convention); rule-ids keep their as-typed case. An empty list with no reason
	 * (`noqa:`) degrades to all rules. Text after the list without a separator, and a reason with no list, are read as
	 * far as they go and carry a `malformed` note, so a directive that silences less than it says is never silent.
	 */
	public static function readNoqa(text: String): Null<NoqaRead> {
		final lower: String = text.toLowerCase();
		if (lower == 'noqa') return { rules: null, malformed: null };
		if (!lower.startsWith('noqa:')) return null;
		final list: String = text.substr('noqa:'.length);
		final rules: Array<String> = [];
		var pos: Int = 0;
		while (true) {
			pos = SourceText.skipSpaces(list, pos, list.length);
			final start: Int = pos;
			if (pos < list.length && isIdStart(list.fastCodeAt(pos))) {
				pos++;
				while (pos < list.length && isIdChar(list.fastCodeAt(pos))) pos++;
			}
			if (pos == start) break;
			rules.push(list.substring(start, pos));
			pos = SourceText.skipSpaces(list, pos, list.length);
			if (pos < list.length && list.fastCodeAt(pos) == ','.code)
				pos++;
			else
				break;
		}
		final reason: String = list.substr(pos).trim();
		if (reason.length == 0) return { rules: rules.length > 0 ? rules : null, malformed: null };
		if (rules.length == 0) return { rules: rules, malformed: 'a reason follows `noqa:` but no rule id' };
		return {
			rules: rules,
			malformed: startsWithSeparator(reason)
				? null : 'the rule list is followed by text without a separator (use ` — `, ` - `, `: ` or `(…)`)'
		};
	}

	/** Every `noqa` comment of `source` with what it says, in source order: the reading the `malformed-noqa` rule reports from. */
	public static function noqaComments(source: String, regions: Array<LexRegion>): Array<{ span: Span, read: NoqaRead }> {
		final out: Array<{ span: Span, read: NoqaRead }> = [];
		for (tok in SourceComments.collectCommentTokens(regions)) {
			final read: Null<NoqaRead> = readNoqa(SourceComments.commentText(source, tok));
			if (read != null) out.push({ span: new Span(tok.from, tok.to), read: read });
		}
		return out;
	}

	/**
	 * The directives of one file, or an empty set when its source was not supplied —
	 * a finding whose file is absent from `files` is kept, which an empty entry list
	 * already expresses.
	 */
	private static function directivesOf(source: Null<String>, regions: Array<LexRegion>): FileDirectives {
		if (source == null) return { index: new LineIndex(''), entries: [] };
		final index: LineIndex = new LineIndex(source);
		return { index: index, entries: collectEntries(source, index, regions) };
	}

	/**
	 * True if any entry silences `rule` (or all rules) for a finding spanning lines
	 * `[fromLine, toLine]`. A `noqa` (single line, `region == false`) hits when its
	 * line falls anywhere in the finding's span — so it lands even when the writer
	 * reflowed the offending statement and the comment ended up on a continuation
	 * line, not the line the finding is reported at. A `CHECKSTYLE` region
	 * (`region == true`) hits when the finding's REPORT line (`fromLine`) is inside
	 * the region — the conventional containment rule; matching the finding's whole
	 * span would let a region silence a wide decl-level finding reported outside it.
	 */
	private static function suppressedInRange(entries: Array<Entry>, fromLine: Int, toLine: Int, rule: String): Bool {
		for (e in entries) {
			final hit: Bool = e.region ? fromLine >= e.lineFrom && fromLine <= e.lineTo : e.lineFrom <= toLine && fromLine <= e.lineTo;
			if (!hit) continue;
			final rules: Null<Array<String>> = e.rules;
			if (rules == null || rules.contains(rule)) return true;
		}
		return false;
	}

	/**
	 * Scan `source` for suppression directives and resolve each to an `Entry`,
	 * resolving comment offsets through `index`, which must be built over that
	 * same `source`. Comments are visited in source order so
	 * `CHECKSTYLE:OFF`/`ON` pairs match by nesting; an unclosed `OFF` extends
	 * to end of file.
	 */
	private static function collectEntries(source: String, index: LineIndex, regions: Array<LexRegion>): Array<Entry> {
		final entries: Array<Entry> = [];
		var openLine: Int = -1;
		for (tok in SourceComments.collectCommentTokens(regions)) {
			final line: Int = index.lineColAt(tok.from).line;
			final text: String = SourceComments.commentText(source, tok);

			if (text.startsWith('CHECKSTYLE:OFF')) {
				if (openLine < 0) openLine = line;
			} else if (text.startsWith('CHECKSTYLE:ON')) {
				if (openLine >= 0) {
					entries.push({
						lineFrom: openLine,
						lineTo: line,
						rules: null,
						region: true
					});
					openLine = -1;
				}
			} else {
				final noqa: Null<Entry> = parseNoqa(text, line);
				if (noqa != null) entries.push(noqa);
			}
		}
		if (openLine >= 0) {
			final lastLine: Int = index.lineColAt(source.length).line;
			entries.push({
				lineFrom: openLine,
				lineTo: lastLine,
				rules: null,
				region: true
			});
		}
		return entries;
	}

	/**
	 * Parse a `noqa` directive from a comment body, or null if the body is not
	 * one: the single-line `Entry` of what `readNoqa` reads. A malformed directive still silences the ids it did read.
	 */
	private static function parseNoqa(text: String, line: Int): Null<Entry> {
		final read: Null<NoqaRead> = readNoqa(text);
		return read == null ? null : {
			lineFrom: line,
			lineTo: line,
			rules: read.rules,
			region: false
		};
	}

	private static function isIdStart(code: Int): Bool {
		return (code >= 'a'.code && code <= 'z'.code)
			|| (code >= 'A'.code && code <= 'Z'.code)
			|| (code >= '0'.code && code <= '9'.code)
			|| code == '_'.code;
	}

	private static function isIdChar(code: Int): Bool {
		return isIdStart(code) || code == '-'.code;
	}

	private static function startsWithSeparator(reason: String): Bool {
		return REASON_SEPARATORS.exists(separator -> reason.startsWith(separator));
	}

}
