package anyparse.grammar.json;

import anyparse.query.NodeTokens;
import anyparse.query.QueryNode;
import anyparse.runtime.Span;
import haxe.Exception;

using StringTools;

/**
 * The `json` grammar's QUERY projection: a JSON document parsed by the span parser and walked onto
 * the engine's `QueryNode` tree by the generated walker (`JsonQueryWalker`), under a synthetic
 * `Document` root — the one tree the query plugin (`JsonQueryPlugin`) and the format-preserving
 * writer (`JsonLayoutWriter`) both read.
 *
 * The vocabulary is the grammar's own (`JValue`'s ctor names), and it is the `--select` vocabulary:
 *
 *  - `Document` — the synthetic root, holding the one top-level value; no span.
 *  - `JObject` — `{ … }`, its children the `Member`s in source order.
 *  - `Member` — one `"key": value` entry, NAMED by its decoded key (`Member:thread-safety`), its
 *    one child the value. Its span runs from the key's opening quote to the value's last byte.
 *  - `JArray` — `[ … ]`, its children the element values in source order.
 *  - `JString` — named by its DECODED value (`JString:api.HttpCall.success`).
 *  - `JNumber`, `JBool`, `JNull` — unnamed; address one by position or `--nth`.
 *
 * Every span but the root value's is tight: it starts at the value's first byte and ends after its
 * last. The span parser's ROOT rule skips the document's leading whitespace itself, so its span
 * starts at offset 0; `parse` tightens it.
 */
@:nullSafety(Strict) final class JsonProjection {

	/** The synthetic root kind. */
	public static final DOCUMENT: String = 'Document';

	/** `{ … }`. */
	public static final OBJECT: String = 'JObject';

	/** One `"key": value` entry of an object (`JEntry`'s `@:spanned` kind). */
	public static final MEMBER: String = 'Member';

	/** `[ … ]`. */
	public static final ARRAY: String = 'JArray';

	/** A string value. */
	public static final STRING: String = 'JString';

	/** Is `node` a container — a `JObject` or a `JArray`? */
	public static inline function isContainer(node: QueryNode): Bool {
		return node.kind == OBJECT || node.kind == ARRAY;
	}

	/** Is `code` JSON whitespace (`JsonFormat.whitespace`)? */
	public static inline function isSpace(code: Int): Bool {
		return JsonFormat.instance.whitespace.indexOf(String.fromCharCode(code)) >= 0;
	}

	/**
	 * The token between two items of a list, read off a two-item array the grammar's own writer spells and its own parser
	 * projects, so the token is the one the grammar declares; null when the projection finds no two items.
	 */
	public static function listSeparator(): Null<String> {
		final probe: String = JValueWriter.write(JArray([JNull, JNull]), JsonFormat.instance.compactWriteOptions);
		final items: Array<QueryNode> = parse(probe).children[0].children;
		final first: Null<Span> = items.length == 2 ? items[0].span : null;
		final second: Null<Span> = items.length == 2 ? items[1].span : null;
		if (first == null || second == null) return null;
		final between: String = probe.substring(first.to, second.from).trim();
		return between.length == 0 ? null : between;
	}

	/** Parse `source` and project it. Throws the parser's `ParseError` on a document that does not parse. */
	public static function parse(source: String): QueryNode {
		final document: QueryNode = new QueryNode(
			DOCUMENT, null,
			[ for (value in JsonQueryWalker.walk(source, false)) tight(value, source) ]
		);
		NodeTokens.attach(document, JsonQueryWalker.parseTokens(source));
		return document;
	}

	/** `node`'s span; every projected node but the synthetic root carries one. */
	public static function spanOf(node: QueryNode): Span {
		final span: Null<Span> = node.span;
		if (span == null) throw new Exception('json: a ${node.kind} node carries no span');
		return span;
	}

	/** The offset of `member`'s `:` — the token the member's own parse matched. */
	public static function colonOf(member: QueryNode, source: String): Int {
		final colon: Null<Span> = member.tokenSpelled(JsonFormat.instance.keyValueSep, source);
		if (colon == null) throw new Exception('json: a member carries no "${JsonFormat.instance.keyValueSep}" token');
		return colon.from;
	}

	/** The offset just past `member`'s key — back from its `:` over the whitespace between. */
	public static function keyEndOf(member: QueryNode, source: String): Int {
		var at: Int = colonOf(member, source);
		while (at > 0 && isSpace(source.fastCodeAt(at - 1))) at--;
		return at;
	}

	/** The root `value` with its span past the document's leading whitespace. */
	private static function tight(value: QueryNode, source: String): QueryNode {
		final span: Span = spanOf(value);
		var from: Int = span.from;
		while (from < span.to && isSpace(source.fastCodeAt(from))) from++;
		return from == span.from ? value : new QueryNode(value.kind, value.name, value.children, new Span(from, span.to));
	}

}
