package anyparse.query;

import anyparse.grammar.json.JsonNative;
import anyparse.query.CompilerFacts.CallFact;
import anyparse.query.CompilerFacts.FactNode;
import anyparse.query.CompilerFacts.FactPos;
import haxe.io.Bytes;

using anyparse.util.Strings;

/** One positioned type a node records for an expression (`FactText.typedSites`). */
typedef TypedSite = {

	final at: Null<FactPos>;
	final type: String;

	/** The member name the expression's text must spell for the site to count; null when any text may carry it. */
	final member: Null<String>;

	/**
	 * For a call's receiver, that call: its range and the member it calls, which the source there must spell for the
	 * receiver to count (null when the call names no member). Null for every other site.
	 */
	final call: Null<{ at: FactPos, member: Null<String> }>;

}

/** A node line's head, read without parsing the line. */
typedef NodeHead = {

	final id: String;
	final file: String;
	final min: Int;
	final max: Int;
	final foreign: Bool;

	/**
	 * Whether no range of its file may claim the node: a body a macro placed (`gen`), a `@:generic` instance's copy of
	 * its generic class's body (`gi`), or a function spliced in from another body (`inl`). Such a node is found by id.
	 */
	final generated: Bool;

}

/**
 * The text side of the compiler facts: reading a facts line without parsing it, the content hash a facts file records
 * per file, and whether a fact the compiler placed at a source range is about the expression written there.
 */
@:nullSafety(Strict) final class FactText {

	/** The `NODE_HEAD` groups of a node's range. */
	private static inline final HEAD_MIN: Int = 3;

	private static inline final HEAD_MAX: Int = 4;

	/** The length of an accessor's `get_`/`set_` prefix. */
	private static inline final ACCESSOR_PREFIX: Int = 4;

	/** The prefix every node line starts with, which the writer guarantees: id, home file, range. */
	private static final NODE_HEAD: EReg = ~/^\{"k":"node","id":("(?:[^"\\]|\\.)*"),"f":("(?:[^"\\]|\\.)*"),"p":\[(\d+),(\d+)\]/;

	/** A position in a file other than its record's: three numbers. */
	private static final FOREIGN_POSITION: EReg = ~/\[\d+,\d+,\d+\]/;

	/** A bare identifier. */
	private static final IDENTIFIER: EReg = ~/^[A-Za-z_][A-Za-z0-9_]*$/;

	/**
	 * The head of a node line — id, home file as written, range — whether it holds a foreign position, and whether its
	 * body was generated; null for a line that is not one.
	 */
	public static function nodeHead(line: String): Null<NodeHead> {
		return NODE_HEAD.match(line) ? {
			id: JsonNative.unquote(NODE_HEAD.matched(1)),
			file: JsonNative.unquote(NODE_HEAD.matched(2)),
			min: Std.parseInt(NODE_HEAD.matched(HEAD_MIN)) ?? 0,
			max: Std.parseInt(NODE_HEAD.matched(HEAD_MAX)) ?? 0,
			foreign: FOREIGN_POSITION.match(line),
			generated: line.indexOf(',"gen":true') >= 0 || line.indexOf(',"gi":true') >= 0 || line.indexOf(',"inl":') >= 0
		} : null;
	}

	/** The `len:md5` of `source` as UTF-8, the hash the facts file records for each file it homes a record in. */
	public static function contentHash(source: String): String {
		final bytes: Bytes = Bytes.ofString(source);
		return '${bytes.length}:${haxe.crypto.Md5.make(bytes).toHex()}';
	}

	/**
	 * A line cut free of the dump it is read from: what still names the line — the last match of a regular expression, a
	 * packed block being filled — holds the line's text and not the dump's.
	 */
	public static function detached(line: String): String {
		return #if js js.Syntax.code('(" " + {0}).slice(1)', line) #else line #end;
	}

	/** Whether `text` is a bare identifier. */
	public static function bare(text: String): Bool {
		return IDENTIFIER.match(text);
	}

	/**
	 * Every positioned type `n` records for an expression, with the member name the expression's text must spell for it
	 * to count (null when any text may carry it): a local's reads only when the asked text is a bare identifier (`bare`),
	 * each by the local's own name — a read the compiler placed at a member's name (the `this` an abstract's accessor is
	 * handed) is not that text's — and a call's receiver only beside that call (`call`): a receiver the compiler placed
	 * at a range whose call the source does not spell (an inlined body's) is not the text's either.
	 */
	public static function typedSites(n: FactNode, bare: Bool): Array<TypedSite> {
		final out: Array<TypedSite> = [];
		for (c in n.calls) if (!onEnclosingReceiver(c)) {
			final member: Null<String> = calledMember(c);
			out.push({
				at: c.at,
				type: c.result,
				member: member,
				call: null
			});
			final receiver: String = c.receiver ?? continue;
			// the callee of a call naming no member (a function value's) is the value at the call's head: the text's own
			final head: Bool = member == null && c.receiverAt?.span.from == c.at.span.from;
			out.push({
				at: c.receiverAt,
				type: receiver,
				member: null,
				call: head ? null : { at: c.at, member: member }
			});
		}
		for (f in n.fields) out.push({
			at: f.at,
			type: f.type,
			member: f.field,
			call: null
		});
		for (v in n.vars) out.push({
			at: v.at,
			type: v.type,
			member: v.name,
			call: null
		});
		if (bare) for (r in n.reads) out.push({
			at: r.at,
			type: r.type,
			member: r.name,
			call: null
		});
		for (s in n.strings) out.push({
			at: s.at,
			type: s.operand,
			member: null,
			call: null
		});
		for (f in n.flows) if (f.via == 'arg' || f.via == 'arr' || f.via == 'obj') out.push({
			at: f.at,
			type: f.from,
			member: null,
			call: null
		});
		for (x in n.news) {
			final id: String = CompilerFacts.baseId(x.type);
			out.push({
				at: x.at,
				type: x.instance,
				member: SourceText.lastSegment(id),
				call: null
			});
		}
		return out;
	}

	/** Whether `text` holds `name` as a whole word; never an empty `name`. */
	public static function mentions(text: String, name: String): Bool {
		// an empty name is no word, and searching for it never ends past the text's last offset
		if (name.length == 0) return false;
		var from: Int = text.indexOf(name);
		while (from >= 0) {
			final before: Int = from == 0 ? ' '.code : text.fastCodeAt(from - 1);
			final end: Int = from + name.length;
			final after: Int = end >= text.length ? ' '.code : text.fastCodeAt(end);
			if (!isWordChar(before) && !isWordChar(after)) return true;
			from = text.indexOf(name, from + 1);
		}
		return false;
	}

	/** Whether `text` holds a call of `name`: the whole word, then its argument list's `(`; never of an empty `name`. */
	public static function spellsCall(text: String, name: String): Bool {
		if (name.length == 0) return false;
		var from: Int = text.indexOf(name);
		while (from >= 0) {
			final before: Int = from == 0 ? ' '.code : text.fastCodeAt(from - 1);
			var next: Int = from + name.length;
			while (next < text.length && text.isSpace(next)) next++;
			if (!isWordChar(before) && next < text.length && text.fastCodeAt(next) == '('.code) return true;
			from = text.indexOf(name, from + 1);
		}
		return false;
	}

	/**
	 * Whether `text` writes a construction of the type `name`: the keyword `keyword` (Haxe `new`), spaces, then `name`, each
	 * a whole word.
	 */
	public static function spellsConstruction(text: String, keyword: String, name: String): Bool {
		var from: Int = text.indexOf(name);
		while (from >= 0) {
			final end: Int = from + name.length;
			final bounded: Bool = (from == 0 || !isWordChar(text.fastCodeAt(from - 1)))
				&& (end >= text.length || !isWordChar(text.fastCodeAt(end)));
			var before: Int = from - 1;
			while (before >= 0 && text.isSpace(before)) before--;
			final start: Int = before + 1 - keyword.length;
			if (
				bounded && before < from - 1 && start >= 0
				&& text.substring(start, before + 1) == keyword
				&& (start == 0 || !isWordChar(text.fastCodeAt(start - 1)))
			)
				return true;
			from = text.indexOf(name, from + 1);
		}
		return false;
	}

	/**
	 * Whether `text` ends, at `end`, with an access of the member `name`: the whole word, preceded by the `.` of a field
	 * access, spaces between allowed.
	 */
	public static function endsAccess(text: String, end: Int, name: String): Bool {
		final from: Int = end - name.length;
		if (from <= 0 || end > text.length || text.substring(from, end) != name) return false;
		if (end < text.length && isWordChar(text.fastCodeAt(end))) return false;
		var dot: Int = from - 1;
		while (dot > 0 && text.isSpace(dot)) dot--;
		return text.fastCodeAt(dot) == '.'.code;
	}

	/** The name a call site's text spells for what it calls — an accessor's property, a local function's binder — or null. */
	private static function calledMember(c: CallFact): Null<String> {
		final target: Null<String> = c.target;
		if (target == null || c.access == 'local' || c.access == 'value') return null;
		if (c.access == 'super') return 'super';
		final name: String = SourceText.lastSegment(target);
		return name.startsWith('get_') || name.startsWith('set_') ? name.substr(ACCESSOR_PREFIX) : name;
	}

	private static function isWordChar(c: Int): Bool {
		return c == '_'.code || c.isLower() || c.isUpper() || c.isDigit();
	}

	/**
	 * Whether the compiler placed the receiver of `c` around the call, where no text writes one: the append of a
	 * comprehension's body to the array it builds sits at the body, on a receiver at the whole comprehension. A call of an
	 * inlined body sits at the callee, its receiver where the text calls it, before or after.
	 */
	private static function onEnclosingReceiver(c: CallFact): Bool {
		final receiver: Null<FactPos> = c.receiverAt;
		return receiver != null && receiver.file == c.at.file && receiver.span.from <= c.at.span.from && receiver.span.to > c.at.span.to;
	}

}
