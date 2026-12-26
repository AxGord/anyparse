package anyparse.query.format;

import anyparse.check.Check.Violation;
import anyparse.check.Severity;
import anyparse.format.text.SExprFormat;
import anyparse.grammar.sexpr.SValue;
import anyparse.grammar.sexpr.SValueWriter;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.Matcher.Match;
import anyparse.query.Meta.MetaHit;
import anyparse.query.Refs.RefHit;
import anyparse.query.Uses.UsesHit;
import anyparse.runtime.LineIndex;
import anyparse.runtime.Span;

using Lambda;

/**
 * S-expression renderer for `apq ast` output.
 *
 * Thin adapter — converts a generic `QueryNode` tree into an `SValue`
 * (the universal S-expression AST in `anyparse.grammar.sexpr`) and
 * delegates serialization to the macro-generated `SValueWriter`. The
 * library claim is that any text format can be expressed declaratively;
 * this file dogfoods the claim for `apq` text output, sister to the
 * JSON renderer in `Json.hx`.
 *
 * Layout:
 *  - `(kind)` — node with no name and no children.
 *  - `(kind name)` — node with a name and no children.
 *  - `(kind child1 child2 ...)` / `(kind name child1 ...)` — full form.
 *
 * Multi-line break-up is owned by the underlying `sepList` Doc primitive
 * driven by `SExprFormat.defaultWriteOptions.lineWidth`. Names containing
 * whitespace / parens / quote characters are emitted as double-quoted
 * strings; bare-safe names use the atom form.
 */
@:nullSafety(Strict) final class Text {

	/**
	 * The `QueryNode.type` slot renders as a `(: <type>)` group between the name and the
	 * children — a slot, so it is NOT one of them, and the `:` head says so at a glance
	 * (`(FinalStmt arr (: (Named Array (Named CodePoint))) (Call (IdentExpr mk)))`).
	 * A node with no declared type prints exactly as it did before the slot existed, and so does one whose
	 * declared type is also one of its children (`sameNode`).
	 */
	private static final TYPE_SLOT_HEAD: String = ':';

	public static function render(node: QueryNode, spans: Bool = false): String {
		return '${SValueWriter.write(toSValue(node, spans), SExprFormat.instance.defaultWriteOptions)}\n';
	}

	/**
	 * `windows` is parallel to `matches` — same length, same order — or EMPTY, and each entry is the
	 * span the `--doc` / `--source` blocks are cut from (`Cli.sourceWindows`). An index past its end
	 * falls back to the node's own span, which is what an empty array means and what this printed
	 * before the window existed. A SHORTER-but-non-empty array is not a supported shape: the caller
	 * builds both from one list.
	 */
	public static function renderMatches(
		matches: Array<QueryNode>, source: String, windows: Array<Null<Span>>, doc: Bool, src: Bool, regions: Array<LexRegion>,
		spans: Bool = false
	): String {
		if (matches.length == 0) return '(no matches)\n';
		final buf: StringBuf = new StringBuf();
		for (i => m in matches) {
			buf.add(SValueWriter.write(toSValue(m, spans), SExprFormat.instance.defaultWriteOptions));
			buf.add('\n');
			appendDocSource(buf, source, i < windows.length ? windows[i] : m.span, doc, src, regions);
		}
		return buf.toString();
	}

	public static function renderRefs(
		file: String, source: String, hits: Array<RefHit>, doc: Bool, src: Bool, regions: Array<LexRegion>, flat: Bool = false
	): String {
		if (hits.length == 0) return '$file: no refs\n';
		final buf: StringBuf = new StringBuf();
		final lineIndex: LineIndex = new LineIndex(source);
		if (!flat) buf.add('$file:\n');
		for (h in hits) {
			final pos: Position = lineIndex.lineColAt(h.span.from);
			buf.add(
				flat
					? '$file:${pos.line}:${pos.col}: [${h.kind.toString()}] ${h.name}'
					: '  ${pos.line}:${pos.col}: [${h.kind.toString()}] ${h.name}'
			);
			final bindingSpan: Null<Span> = h.bindingSpan;
			if (bindingSpan != null && bindingSpan.from != h.span.from) {
				final bp: Position = lineIndex.lineColAt(bindingSpan.from);
				buf.add(' -> ${bp.line}:${bp.col}');
			}
			buf.add('\n');
			appendDocSource(buf, source, h.span, doc, src, regions);
		}
		return buf.toString();
	}

	public static function renderUses(
		file: String, source: String, hits: Array<UsesHit>, doc: Bool, src: Bool, flat: Bool = false, regions: Array<LexRegion>
	): String {
		if (hits.length == 0) return '$file: no uses\n';
		final buf: StringBuf = new StringBuf();
		final lineIndex: LineIndex = new LineIndex(source);
		if (!flat) buf.add('$file:\n');
		for (h in hits) {
			final pos: Position = lineIndex.lineColAt(h.span.from);
			buf.add(flat ? '$file:${pos.line}:${pos.col}: ${h.name}\n' : '  ${pos.line}:${pos.col}: ${h.name}\n');
			appendDocSource(buf, source, h.span, doc, src, regions);
		}
		return buf.toString();
	}

	public static function renderMeta(file: String, source: String, hits: Array<MetaHit>, flat: Bool = false): String {
		if (hits.length == 0) return '$file: no meta\n';
		final buf: StringBuf = new StringBuf();
		final lineIndex: LineIndex = new LineIndex(source);
		if (!flat) buf.add('$file:\n');
		for (h in hits) {
			final span: Null<Span> = h.metaSpan;
			if (span != null) {
				final pos: Position = lineIndex.lineColAt(span.from);
				buf.add(flat ? '$file:${pos.line}:${pos.col}: ' : '  ${pos.line}:${pos.col}: ');
			} else if (flat) {
				buf.add('$file: ');
			} else {
				buf.add('  (no-span): ');
			}
			buf.add(h.annotation);
			if (h.args.length > 0) {
				buf.add('(');
				buf.add(h.args.join(', '));
				buf.add(')');
			}
			buf.add(' on ${h.declKind}');
			final dn: Null<String> = h.declName;
			if (dn != null) buf.add(' $dn');
			buf.add('\n');
		}
		return buf.toString();
	}

	/**
	 * Grouped-by-file rendering of check violations, sister to
	 * `renderRefs` / `renderUses` / `renderMeta`. Each line is
	 * `  <line>:<col>: [<severity>] <message> (<rule>)`; a violation with
	 * no span (the check could not resolve one) renders `(no-span)` in the
	 * coordinate slot, matching `renderMeta`, and one no fix may act on ends
	 * with why (`Violation.withheld`). The caller groups violations
	 * per file and passes the matching source for coordinate resolution.
	 */
	public static function renderViolations(file: String, source: String, violations: Array<Violation>, flat: Bool = false): String {
		if (violations.length == 0) return '$file: no violations\n';
		final buf: StringBuf = new StringBuf();
		// a finding naming no file (a rule's own option it could not read) is headed by what it is
		final heading: String = file == '' ? '(no file)' : file;
		// One line index for the file beats `Span.lineCol` per finding: that counts
		// newlines from byte zero every time, so a file with many findings re-scanned
		// its own source once per line reported. `lineColAt` is documented as exactly
		// equivalent, clamps included. Same shape in every renderer below.
		final lineIndex: LineIndex = new LineIndex(source);
		if (!flat) buf.add('$heading:\n');
		for (v in violations) {
			final span: Null<Span> = v.span;
			if (span != null) {
				final pos: Position = lineIndex.lineColAt(span.from);
				buf.add(flat ? '$heading:${pos.line}:${pos.col}: ' : '  ${pos.line}:${pos.col}: ');
			} else if (flat) {
				buf.add('$heading: ');
			} else {
				buf.add('  (no-span): ');
			}
			final severity: Severity = v.severity;
			final withheld: Null<String> = v.withheld;
			buf.add('[${severity.label()}] ${v.message} (${v.rule})${withheld == null ? '' : ' — not fixed: $withheld'}\n');
		}
		return buf.toString();
	}

	public static function renderSearchMatches(file: String, source: String, matches: Array<Match>, flat: Bool = false): String {
		if (matches.length == 0) return '$file: no matches\n';
		final buf: StringBuf = new StringBuf();
		final lineIndex: LineIndex = new LineIndex(source);
		if (!flat) buf.add('$file:\n');
		for (m in matches) {
			final pos: Position = lineIndex.lineColAt(m.span.from);
			buf.add(flat ? '$file:${pos.line}:${pos.col}: match' : '  ${pos.line}:${pos.col}: match');
			final bindingsCount: Int = countBindings(m);
			if (bindingsCount > 0) {
				buf.add(' (');
				var first: Bool = true;
				for (name => bound in m.bindings) {
					if (!first) buf.add(', ');
					first = false;
					buf.add(name);
					buf.add('=');
					buf.add(summariseBound(source, bound));
				}
				buf.add(')');
			}
			buf.add('\n');
		}
		return buf.toString();
	}

	private static inline function indentBlock(text: String): String {
		return '  ' + text.split('\n').join('\n  ') + '\n';
	}

	private static inline function countBindings(m: Match): Int {
		return m.bindings.count();
	}

	/**
	 * Emit the optional `--doc` / `--source` blocks after a hit line.
	 * Each block is 2-space indented and followed by a blank line.
	 * No-op when neither flag is set or nothing resolves — so default
	 * output is unchanged.
	 */
	private static function appendDocSource(
		buf: StringBuf, source: String, span: Null<Span>, doc: Bool, src: Bool, regions: Array<LexRegion>
	): Void {
		if (doc) {
			final d: Null<String> = SourceSlice.leadingDoc(source, span, regions);
			if (d != null) {
				buf.add(indentBlock(d));
				buf.add('\n');
			}
		}
		if (!src) return;
		final s: String = SourceSlice.slice(source, span);
		if (s.length <= 0) return;
		buf.add(indentBlock(s));
		buf.add('\n');
	}

	private static function summariseBound(source: String, bound: QueryNode): String {
		// Name-position binding (e.g. `$E` in `new $E(...)`) records the
		// matched name string in `bound.name`; the span is borrowed from
		// the parent enum and is not source-tight to the name. Prefer
		// the name string directly so the summary reads `E=IoError` not
		// `E=new IoError(...)`.
		if (bound.kind == 'NameOnly') {
			final n: Null<String> = bound.name;
			return n ?? '';
		}
		final span: Null<Span> = bound.span;
		if (span == null) return '?';
		final from: Int = span.from < 0 ? 0 : span.from;
		final to: Int = span.to > source.length ? source.length : span.to;
		if (from >= to) return '';
		final slice: String = source.substring(from, to);
		final flat: String = slice.replace('\n', ' ').replace('\r', '');
		return flat.trim();
	}

	private static function toSValue(node: QueryNode, spans: Bool = false): SValue {
		final items: Array<SValue> = [SAtom(node.kind)];
		final n: Null<String> = node.name;
		if (n != null) items.push(makeNameValue(n));
		if (spans) {
			final span: Null<Span> = node.span;
			if (span != null) items.push(SAtom('@${span.from}-${span.to}'));
		}
		final declared: Null<QueryNode> = node.type;
		if (declared != null && !node.children.exists(c -> sameNode(c, declared)))
			items.push(SList([SAtom(TYPE_SLOT_HEAD), toSValue(declared, spans)]));
		for (c in node.children) items.push(toSValue(c, spans));
		return SList(items);
	}

	/**
	 * Whether `child` is the node the `type` slot `declared` projects again — same kind, same span. An
	 * annotation the projection also publishes as a child (an anonymous structure, an abstract's underlying
	 * type) prints once, as the child.
	 */
	private static function sameNode(child: QueryNode, declared: QueryNode): Bool {
		final a: Null<Span> = child.span;
		final b: Null<Span> = declared.span;
		return child.kind == declared.kind && a != null && b != null && a.from == b.from && a.to == b.to;
	}

	/**
	 * Pick `SAtom` for bare-safe names (no whitespace, no parens, no
	 * quotes); `SString` otherwise. Keeps simple Haxe identifiers
	 * unquoted while still handling pathological corner cases.
	 */
	private static function makeNameValue(name: String): SValue {
		return isSafeAtom(name) ? SAtom(name) : SString(name);
	}

	private static function isSafeAtom(s: String): Bool {
		if (s.length == 0) return false;
		for (i in 0...s.length) {
			final c: Int = s.fastCodeAt(i);
			if (c <= ' '.code) return false;
			if (c == '('.code || c == ')'.code || c == '"'.code) return false;
		}
		return true;
	}

}
