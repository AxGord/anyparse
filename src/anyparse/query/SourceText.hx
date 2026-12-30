package anyparse.query;

using anyparse.util.Strings;
using Lambda;

import anyparse.runtime.Span;

/**
 * Character-, word- and line-level primitives over RAW source text. Nothing here reads the
 * projected tree, asks the grammar plugin anything, or knows what language it is looking at:
 * every member takes a string (plus offsets) and answers a question the scanner underneath
 * every span computation needs — is this byte an identifier character, where does this line
 * start, where is the first word-boundary occurrence of this name inside this window.
 *
 * Lifted out of `RefactorSupport` as one responsibility: it is what the two highest-fan-in
 * members of that type (`isSpace`, `isIdentChar`) belong to, and it is the layer every other
 * extracted module sits on. Keeping it separate is what makes those modules readable — a body
 * that scans text calls this by name rather than reaching into a grab-bag.
 */
@:nullSafety(Strict) final class SourceText {

	/**
	 * How many characters of the offending source a refusal diagnostic quotes back — an unparsed
	 * conditional-compilation region, or the declaration line a doc comment was about to lose —
	 * enough to recognise it in the file, short enough to keep the message one line.
	 */
	public static inline final REGION_EXCERPT_CHARS: Int = 60;

	/** The lowest byte value that TERMINATES an ANSI CSI sequence (`stripAnsi`); everything below it is a parameter. */
	private static inline final CSI_FINAL_MIN: Int = 0x40;

	/** The largest value an `Int` holds; `parseStrictInt` refuses anything above it. */
	private static inline final MAX_INT: Float = 2147483647;

	/** The ESC that opens every ANSI control sequence (`stripAnsi`). */
	private static final ESCAPE: String = '\x1b';

	/**
	 * The last dotted segment of `dotted` — the simple name a plain import binds
	 * (`pkg.sub.Foo` -> `Foo`), and the whole string when it carries no dot at all.
	 *
	 * Purely textual: it splits on the LAST `.` and asks nothing of the tree, so it
	 * is equally correct for an import payload, a canonical type path, a `using`
	 * target and a dotted field path. Callers that need the module-vs-sub-type
	 * distinction (`pkg.Mod.Sub`) must resolve that themselves — this returns `Sub`.
	 */
	public static inline function lastSegment(dotted: String): String {
		final dot: Int = dotted.lastIndexOf('.');
		return dot < 0 ? dotted : dotted.substring(dot + 1);
	}

	/** `dotted` without its last segment — `a.b.C` -> `a.b`, `a.*` -> `a`, `C` -> `` — the counterpart of `lastSegment`. */
	public static inline function parentPath(dotted: String): String {
		final dot: Int = dotted.lastIndexOf('.');
		return dot < 0 ? '' : dotted.substring(0, dot);
	}

	/**
	 * Whether `spelled` — a dotted name the tree carries as ONE leaf, a qualified type reference or an
	 * import / using payload — answers a query for the SIMPLE name `target` through its last segment
	 * (`pkg.Mod.T` answers `T`; `Mod.WrapBodyOpts` does not answer `BodyOpts`, which `endsWith` would).
	 *
	 * A dotted `target` never answers here — a last segment carries no dot — so a query that spells a
	 * path stays the caller's own exact compare and `Other.T` cannot answer `Mod.T`. This is the
	 * ONE spelling of the widening — `Uses` reads it for a qualified type reference, `Lit` for an import
	 * leaf — and every consumer is opt-in, because a REWRITER handed a whole dotted path would splice
	 * it whole (`CrossRename` owns that arithmetic through `RefactorSupport.qualifiedPaths`).
	 */
	public static inline function answersSimpleName(spelled: String, target: String): Bool {
		return lastSegment(spelled) == target;
	}

	/** A name is renameable when it is a valid identifier and not `this`. */
	public static inline function isRenameableName(name: Null<String>): Bool {
		return name != null && name != 'this' && name.isIdentifier();
	}

	/**
	 * Does `s` begin with an upper-case ASCII letter — the Haxe convention a type name
	 * follows, distinguishing a type reference from a lower-case value / package segment?
	 */
	public static inline function isUpperInitial(s: String): Bool {
		final c: Int = s.fastCodeAt(0);
		return c.isUpper();
	}

	/** Is `c` an ASCII space / tab / newline / carriage return? */
	public static inline function isSpace(c: Int): Bool {
		return c == ' '.code || c == '\t'.code || c == '\n'.code || c == '\r'.code;
	}

	/** Whether `code` is whitespace that does NOT end a line — space, tab, carriage return. */
	public static inline function isHorizontalSpace(code: Int): Bool {
		return code == ' '.code || code == '\t'.code || code == '\r'.code;
	}

	/**
	 * The qualifier written directly before `at`: the run of names each followed by a dot that ends there (`a.b.` for
	 * `a.b.X` at the `X`), empty when `at` sits inside a name or no dot precedes it.
	 */
	public static function qualifierBefore(source: String, at: Int): String {
		if (at <= 0 || at > source.length || source.fastCodeAt(at - 1) != '.'.code) return '';
		var from: Int = at - 1;
		while (from > 0) {
			final c: Int = source.fastCodeAt(from - 1);
			if (!c.isIdentChar() && c != '.'.code) break;
			from--;
		}
		return source.substring(from, at);
	}

	/** Whether `text` is one dotted name of identifier segments (`a.b.C`, `C`), with no space or other character. */
	public static function isDottedName(text: String): Bool {
		if (text.length == 0 || text.fastCodeAt(0) == '.'.code || text.fastCodeAt(text.length - 1) == '.'.code) return false;
		for (i in 0...text.length) {
			final c: Int = text.fastCodeAt(i);
			if (!c.isIdentChar() && c != '.'.code) return false;
		}
		return true;
	}

	/** `text` with every space, tab, CR and LF removed — the form two source fragments are compared in when layout is irrelevant. */
	public static function withoutSpace(text: String): String {
		final out: StringBuf = new StringBuf();
		for (i in 0...text.length) if (!isSpace(text.fastCodeAt(i))) out.addChar(text.fastCodeAt(i));
		return out.toString();
	}

	/**
	 * `text` with every run of `isSpace` characters collapsed to one space and both ends trimmed —
	 * how a multi-line expression is quoted on one message line.
	 */
	public static function collapseSpaces(text: String): String {
		final buf: StringBuf = new StringBuf();
		var prevSpace: Bool = false;
		for (i in 0...text.length) {
			final c: Int = text.fastCodeAt(i);
			if (isSpace(c)) {
				if (!prevSpace) buf.addChar(' '.code);
				prevSpace = true;
			} else {
				buf.addChar(c);
				prevSpace = false;
			}
		}
		return buf.toString().trim();
	}

	/**
	 * Offset of the first word-boundary occurrence of `name` within
	 * `[span.from, span.to)`, or -1 when not found. A word boundary
	 * requires the characters immediately before and after the match to
	 * be non-identifier characters (or the span edge), so renaming `x`
	 * inside `var x = xs[0]` matches the binding `x`, not the `x` inside
	 * `xs`.
	 */
	public static function identTokenOffset(source: String, span: Span, name: String): Int {
		final from: Int = span.from < 0 ? 0 : span.from;
		final to: Int = span.to <= source.length ? span.to : source.length;
		var i: Int = from;
		while (i + name.length <= to) {
			final at: Int = source.indexOf(name, i);
			if (at < 0 || at + name.length > to) return -1;
			final beforeOk: Bool = at == 0 || !source.fastCodeAt(at - 1).isIdentChar();
			final afterIdx: Int = at + name.length;
			final afterOk: Bool = afterIdx >= source.length || !source.fastCodeAt(afterIdx).isIdentChar();
			if (beforeOk && afterOk) return at;
			i = at + 1;
		}
		return -1;
	}

	/**
	 * The offset just past the whitespace run starting at `from`, bounded by `stop`.
	 * Whitespace ONLY — a comment stops the scan, which is what a caller reading tokens
	 * out of source text wants: `LexicalRegions.skipTrivia` swallows comments and so hides them
	 * from a comment guard. The canonical home for the hand-scan of a declaration head;
	 * `redundant-property-access` is its first caller, and the private copies still in
	 * `trivial-getter` / `redundant-map-iter-key` / `map-keys-lookup` belong here too.
	 */
	public static function skipSpaces(source: String, from: Int, stop: Int): Int {
		var i: Int = from;
		while (i < stop && isSpace(source.fastCodeAt(i))) i++;
		return i;
	}

	/**
	 * Parse a non-negative decimal integer, returning null when the string
	 * has any non-digit character — so a coordinate like `3:1x` or a
	 * permutation index `2x` is rejected rather than silently resolving to
	 * the leading digits. Shared by the CLI coordinate parser and the
	 * change-signature permutation parser.
	 */
	public static function parseStrictInt(s: String): Null<Int> {
		if (s.length == 0) return null;
		for (j in 0...s.length) {
			final c: Int = s.fastCodeAt(j);
			if (c < '0'.code || c > '9'.code) return null;
		}
		// Past Int32 a JS target hands back a double that is no Int, which every later `Std.int` would wrap.
		final value: Float = Std.parseFloat(s);
		return value > MAX_INT ? null : Std.int(value);
	}

	/** `parseStrictInt` with one optional leading `-`: the whole token is an integer in Int32 range, or null. */
	public static function parseStrictSignedInt(s: String): Null<Int> {
		final negative: Bool = s.length > 0 && s.fastCodeAt(0) == '-'.code;
		final digits: Null<Int> = parseStrictInt(negative ? s.substring(1) : s);
		return digits == null || !negative ? digits : -digits;
	}

	/**
	 * The whitespace prefix of the line `from` sits on, or `''` when anything else precedes that
	 * offset on the line. A multi-statement splice re-indents its continuation lines with this, so
	 * the rewritten region still reads as source for the round trip that parses it back; the writer
	 * re-indents the whole file afterwards regardless.
	 */
	public static function lineIndentAt(source: String, from: Int): String {
		final prefix: String = source.substring(lineStartOf(source, from), from);
		return prefix.trim() == '' ? prefix : '';
	}

	/**
	 * Is the source spanned by `span` — with its first and last byte stripped
	 * (a brace-delimited block's `{` / `}`) — whitespace-only? A block holding
	 * only a comment is non-blank: a comment carries no statement, but it is
	 * source a fix must not silently discard (it may be the only trace of
	 * intent behind an otherwise-empty block). Shared by `empty-block` (an
	 * empty `{}` control-flow body) and `constant-condition` (a dead branch a
	 * fix would eliminate).
	 */
	public static function isBlankSpan(span: Span, source: String): Bool {
		final inner: String = source.substring(span.from + 1, span.to - 1);
		return inner.trim() == '';
	}

	/**
	 * The offset just past the first token at `from` — the run of identifier characters
	 * when `from` is on one (a name / keyword), else the single delimiter / operator
	 * character. Lets a cursor land anywhere within a node's opening token and still
	 * resolve the node, matching the forgiving `ast --at` rather than an exact `span.from`.
	 */
	public static function firstTokenEnd(source: String, from: Int): Int {
		if (from < 0 || from >= source.length) return from;
		if (!source.fastCodeAt(from).isIdentChar()) return from + 1;
		var i: Int = from + 1;
		while (i < source.length && source.fastCodeAt(i).isIdentChar()) i++;
		return i;
	}

	/**
	 * Whether `text` contains a comma outside any `()`/`[]`/`{}` nesting and outside a
	 * string literal — the multi-declaration separator of `var i, j = n`. `<>` is
	 * deliberately not tracked (a generic type-parameter comma reads as top-level,
	 * which consumers treat conservatively).
	 * Whether `decl` is a MULTI-declarator list (`var a = 1, b = 2` / `var a, b`) rather than a
	 * single binding — every binding after the first projects as a continuation node, so the
	 * question the grammar already answers is asked of the TREE. `continuationKinds` is the
	 * plugin's `localDeclContinuationKinds` (Haxe: `VarMore`). Supersedes scanning the
	 * declaration's source text for a separator comma: no character-level scan can tell
	 * `var a = 1, b = 2` from the comma inside a `Map<K, V>` annotation, and reading the latter
	 * as a separator makes a rewrite refuse a shape it handles perfectly.
	 */
	public static function isMultiDeclarator(decl: QueryNode, continuationKinds: Array<String>): Bool {
		return decl.children.exists(child -> continuationKinds.contains(child.kind));
	}

	/**
	 * Whether only spaces and tabs separate `at` from the start of its line — the test that
	 * tells a declaration's own leading comment from the PREVIOUS declaration's trailing
	 * one. Both end just above the next declaration and are equally adjacent to it; only
	 * the line the comment opens on says whose it is.
	 */
	public static function startsItsLine(source: String, at: Int): Bool {
		var i: Int = at - 1;
		while (i >= 0 && (source.fastCodeAt(i) == ' '.code || source.fastCodeAt(i) == '\t'.code)) i--;
		return i < 0 || source.fastCodeAt(i) == '\n'.code;
	}

	/**
	 * `name` respelled UPPER_SNAKE: leading and internal underscores separate segments, and so does
	 * every capital that OPENS a word — one preceded by a lower-case letter or a digit (`cellsNum` ->
	 * `CELLS_NUM`), or one closing an acronym run before a new word (`urlPath` -> `URL_PATH`). An
	 * already-UPPER_SNAKE name survives unchanged.
	 *
	 * Shared rather than per-consumer: `field-init-in-constructor` derives a hoisted constant's name
	 * from a field's, and the `naming` autofix derives a constant's SECOND conforming spelling from
	 * its first — one question, and two copies of this answer would drift on the next acronym case.
	 */
	public static function upperSnake(name: String): String {
		final segments: Array<String> = [];
		var current: StringBuf = new StringBuf();
		for (i in 0...name.length) {
			final code: Int = name.fastCodeAt(i);
			if (code == '_'.code || (code.isUpper() && current.length > 0 && opensWord(name, i))) {
				if (current.length > 0) segments.push(current.toString());
				current = new StringBuf();
			}
			if (code != '_'.code) current.addChar(code);
		}
		if (current.length > 0) segments.push(current.toString());
		return segments.join('_').toUpperCase();
	}

	/**
	 * `name` with its leading capital run lower-cased the way a camelCase VALUE name spells a type's: `Point` → `point`,
	 * `SidebarTabEvent` → `sidebarTabEvent`, an acronym run up to the capital that opens the next word `URLLoader` →
	 * `urlLoader`, and a run with no lower-case letter after it entirely `IO` → `io`, `MD5Hash` → `md5Hash`. A name not
	 * starting upper-case comes back unchanged.
	 *
	 * Shared: `introduce-parameter-object` names its parameter after the structure's type, `shadowing-local`'s fix a
	 * declaration after its written type.
	 */
	public static function lowerCamel(name: String): String {
		var run: Int = 0;
		while (run < name.length && name.fastCodeAt(run).isUpper()) run++;
		final wordOpensAtRunEnd: Bool = run > 1 && run < name.length && name.fastCodeAt(run).isLower();
		final cut: Int = wordOpensAtRunEnd ? run - 1 : run;
		return name.substr(0, cut).toLowerCase() + name.substr(cut);
	}

	/**
	 * A single-line excerpt of `span`'s source text for a diagnostic — whitespace runs collapsed
	 * to one space and the result capped at `REGION_EXCERPT_CHARS`, so a region spanning several
	 * source lines still names itself in one message line.
	 */
	public static function regionExcerpt(source: String, span: Span): String {
		return regionsExcerpt(source, [span]);
	}

	/**
	 * The same excerpt over SEVERAL disjoint runs, joined by `…` where the bytes between
	 * them are elided.
	 *
	 * The caller is a diagnostic quoting the parts of a construct a model DROPPED, and those
	 * are not always one run: an unbalanced `#if` region whose node kept children inside it
	 * has raw scaffolding on both sides of them, and quoting from the first raw byte to the
	 * last would put formatted code inside a sentence that says the writer re-emits it
	 * verbatim. One run in, one run out — the single-span form above is this function with a
	 * one-element array, so the truncation rule has one copy.
	 */
	public static function regionsExcerpt(source: String, spans: Array<Span>): String {
		final parts: Array<String> = spans.map(s -> ~/\s+/g.replace(source.substring(s.from, s.to), ' ').trim());
		final flat: String = parts.filter(p -> p.length > 0).join(' … ');
		return flat.length <= REGION_EXCERPT_CHARS ? flat : '${flat.substr(0, REGION_EXCERPT_CHARS)}...';
	}

	/**
	 * Whether `source` spells `name` as a standalone identifier token anywhere inside `span`.
	 *
	 * A `#`-prefixed spelling is skipped: `#end` / `#if` / `#else` are the directive keywords that
	 * DELIMIT the region, not references inside it, and every such region ends in one — counting
	 * them would refuse every rename of a binding called `end` in any file carrying a splice.
	 */
	public static function mentionsIdent(source: String, span: Span, name: String): Bool {
		var at: Int = source.indexOf(name, span.from);
		while (at >= 0 && at + name.length <= span.to) {
			if (standaloneIdentAt(source, name, at) && (at == 0 || source.fastCodeAt(at - 1) != '#'.code)) return true;
			at = source.indexOf(name, at + 1);
		}
		return false;
	}

	/** Index of the first character of the line containing `i` (just past the preceding newline). */
	public static function lineStartOf(source: String, i: Int): Int {
		final nl: Int = source.lastIndexOf('\n', i);
		return nl < 0 ? 0 : nl + 1;
	}

	/** The source text under `node`'s span, or null when the node carries none. */
	public static function nodeText(node: QueryNode, source: String): Null<String> {
		final span: Null<Span> = node.span;
		return span == null ? null : source.substring(span.from, span.to);
	}

	/** `block` without its leading and trailing line breaks — the edge trim a cut member block gets before it is re-inserted. */
	public static function trimNewlineEdges(block: String): String {
		var from: Int = 0;
		while (from < block.length) {
			final c: Int = block.fastCodeAt(from);
			if (c == '\n'.code || c == '\r'.code)
				from++
			else
				break;
		}
		var to: Int = block.length;
		while (to > from) {
			final c: Int = block.fastCodeAt(to - 1);
			if (c == '\n'.code || c == '\r'.code)
				to--
			else
				break;
		}
		return block.substring(from, to);
	}

	/**
	 * `text` with its ANSI escape sequences removed: every CSI sequence (`ESC [`, parameter and intermediate bytes, one final
	 * byte in 0x40..0x7E) whole — a colour code (`ESC[31m`) as much as an erase (`ESC[2K`) or a cursor move — and any other
	 * ESC alone. A compiler's `-D message.reporting=pretty` diagnostics and a coloured test transcript both carry them, and
	 * nothing that reads either wants them.
	 */
	public static function stripAnsi(text: String): String {
		if (!text.contains(ESCAPE)) return text;
		final out: StringBuf = new StringBuf();
		var i: Int = 0;
		while (i < text.length) {
			if (text.charAt(i) != ESCAPE) {
				out.add(text.charAt(i));
				i++;
				continue;
			}
			i++;
			if (text.charAt(i) != '[') continue;
			i++;
			while (i < text.length && text.fastCodeAt(i) < CSI_FINAL_MIN) i++;
			i++;
		}
		return out.toString();
	}

	/**
	 * Whether the first non-whitespace byte at or after `nameEnd` (the end of a field name)
	 * is `(` — a property accessor head (`var x(get, null)`), which the projection drops.
	 */
	public static function isProperty(source: String, nameEnd: Int): Bool {
		final n: Int = source.length;
		var i: Int = nameEnd;
		while (i < n && isSpace(source.fastCodeAt(i))) i++;
		return i < n && source.fastCodeAt(i) == '('.code;
	}

	/**
	 * `text` on one line — whitespace runs collapsed to one space — capped at `limit` characters with a trailing `…`, so a
	 * multi-line fragment still names itself in a single diagnostic line.
	 */
	public static function excerpt(text: String, limit: Int): String {
		final flat: String = collapseSpaces(text);
		return flat.length > limit ? '${flat.substring(0, limit)}…' : flat;
	}

	/**
	 * The first offset at or after `from` that is not horizontal whitespace: it stops at the
	 * line's `\n`, or at the source's end, so a blank rest of line resolves to its own line end.
	 */
	public static function spaceEndFrom(source: String, from: Int): Int {
		var p: Int = from;
		while (p < source.length && isHorizontalSpace(source.fastCodeAt(p))) p++;
		return p;
	}

	/**
	 * Whether the declaration headed by `decl` binds several names together from an ANNOTATED initializer (`var err, _,
	 * remote = @await query(q);`) — the one answer to "is this multi-name declaration one unit whose names keep their
	 * number and order". A build macro reads such a declaration whole and gives the annotated value's several results to the
	 * names, so splitting it or dropping a name breaks the class. Any annotation counts, since which one a macro reads is
	 * the macro's choice, and any declarator may hold it; one nested deeper in an initializer yields a single value there
	 * and does not count.
	 *
	 * `continuationKinds` is `RefShape.localDeclContinuationKinds`, `annotationKinds` is `RefShape.prefixAnnotationKinds`.
	 */
	public static function bindsNamesTogether(decl: QueryNode, continuationKinds: Array<String>, annotationKinds: Array<String>): Bool {
		return isMultiDeclarator(decl, continuationKinds) && hasAnnotatedInitializer(decl, continuationKinds, annotationKinds);
	}

	/** Whether the occurrence of `name` at `at` in `head` stands alone — no identifier character on either side. */
	private static inline function standaloneIdentAt(head: String, name: String, at: Int): Bool {
		final after: Int = at + name.length;
		return (at == 0 || !head.fastCodeAt(at - 1).isIdentChar()) && (after >= head.length || !head.fastCodeAt(after).isIdentChar());
	}

	/** True when the capital at `at` OPENS a word: it follows a non-capital, or it closes an acronym run before a new word. */
	private static function opensWord(name: String, at: Int): Bool {
		if (!name.fastCodeAt(at - 1).isUpper()) return true;
		final next: Int = at + 1 < name.length ? name.fastCodeAt(at + 1) : 0;
		return next.isLower();
	}

	/** Whether `link` or a declarator after it in the right-recursive chain has an annotation as its own initializer. */
	private static function hasAnnotatedInitializer(
		link: QueryNode, continuationKinds: Array<String>, annotationKinds: Array<String>
	): Bool {
		return link.children.exists(child ->
			continuationKinds.contains(child.kind)
				? hasAnnotatedInitializer(child, continuationKinds, annotationKinds)
				: annotationKinds.contains(child.kind)
		);
	}

}
