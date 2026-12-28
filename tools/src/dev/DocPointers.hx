package dev;

import anyparse.grammar.haxe.lit.HxStringEscape;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.NodeShape;
import anyparse.query.QueryNode;
import anyparse.query.Refs;
import anyparse.query.ShapeVocab;
import anyparse.query.StringFold.StringFoldSupport;
import anyparse.runtime.Span;
import haxe.Exception;
import haxe.io.Path;

using StringTools;
using Lambda;

/**
 * The one answer to "does a source that names a document in a string read it, or only point a reader at it". A string points
 * when it is a piece of a text of several lines that its function returns, as a concatenation or through a local `StringBuf`
 * that does nothing else, and it holds more than a name (a space): such a value is no path to open and no command to run.
 * Every other use (an argument, a constant, a name alone in its string) stays a read, since what takes it is not known here.
 */
@:nullSafety(Strict) final class DocPointers {

	private static final DOCUMENT: String = 'md';
	private static final BUFFER: String = 'StringBuf';
	private static final APPEND: String = 'add';
	private static final RESULT: String = 'toString';

	/** The value of each `return`. */
	private final _returned: Array<QueryNode> = [];

	/** What each `<name>.add(…)` appends, by the offset of the name. */
	private final _appended: Map<Int, QueryNode> = [];

	/** The offset of the name in each `return <name>.toString()`. */
	private final _results: Array<Int> = [];

	private final _source: String;
	private final _root: QueryNode;
	private final _shape: RefShape;
	private final _strings: StringFoldSupport;
	private final _literals: Array<String>;
	private final _interpolating: Array<String>;
	private final _locals: Array<String>;
	private final _returns: Array<String>;

	private function new(source: String, root: QueryNode, shape: RefShape, strings: StringFoldSupport) {
		_source = source;
		_root = root;
		_shape = shape;
		_strings = strings;
		_literals = shape.stringLiteralKinds ?? [];
		_interpolating = shape.interpolatingStringKinds ?? [];
		_locals = shape.localDeclKinds ?? [];
		_returns = ShapeVocab.returnKinds(shape);
		collect(root);
	}

	private function collect(node: QueryNode): Void {
		if (_returns.contains(node.kind)) for (value in node.children) {
			_returned.push(value);
			final from: Null<Int> = receiverOf(value, RESULT)?.span?.from;
			if (from != null) _results.push(from);
		}
		final from: Null<Int> = receiverOf(node, APPEND)?.span?.from;
		if (from != null) _appended[from] = node.children[1];
		for (child in node.children) collect(child);
	}

	/** The source with each piece of text that points blanked out in place. */
	private function cut(): String {
		var out: String = _source;
		for (value in _returned) for (span in pointing(piecesOf(value)))
			out = out.substring(0, span.from) + ''.rpad(' ', span.to - span.from) + out.substring(span.to);
		return out;
	}

	/** The texts of `pieces`, one value's, that hold more than a name; none when the value is a single line. */
	private function pointing(pieces: Array<QueryNode>): Array<Span> {
		final texts: Array<Span> = pieces.flatMap(textsOf);
		return texts.exists(span -> holds(span, '\n'.code)) ? texts.filter(span -> holds(span, ' '.code)) : [];
	}

	/** The expressions the returned `value` is put together from: itself, or what its buffer was given. */
	private function piecesOf(value: QueryNode): Array<QueryNode> {
		final buffer: Null<QueryNode> = receiverOf(value, RESULT);
		return buffer == null ? [value] : appendedTo(buffer);
	}

	/** What the buffer the local `name` reads was given; nothing when it is no buffer made here or is used in any other way. */
	private function appendedTo(name: QueryNode): Array<QueryNode> {
		final hits: Array<RefHit> = Refs.find(name.name ?? '', _root, _shape);
		final binding: Null<QueryNode> = hits.find(hit -> hit.span.from == name.span?.from)?.bindingNode;
		if (binding == null || !_locals.contains(binding.kind) || !binding.children.exists(made -> made.name == BUFFER)) return [];
		final out: Array<QueryNode> = [];
		for (hit in hits) if (hit.bindingNode == binding && hit.kind != RefKind.Decl) {
			final piece: Null<QueryNode> = _appended[hit.span.from];
			if (piece != null)
				out.push(piece)
			else if (!_results.contains(hit.span.from))
				return [];
		}
		return out;
	}

	/** The literal texts of `node`, a string or a concatenation of them; what a hole or a call in it holds is no text of its. */
	private function textsOf(node: QueryNode): Array<Span> {
		final span: Null<Span> = node.span;
		return if (node.kind == _strings.concatKind())
			node.children.flatMap(textsOf)
		else if (_interpolating.contains(node.kind))
			[ for (part in node.children) if (part.kind == _shape.stringInterpTextKind && part.span != null) part.span ]
		else if (span != null && _literals.contains(node.kind))
			[new Span(span.from + 1, span.to - 1)]
		else
			[];
	}

	/** Whether the literal text at `span` denotes the character `code`, escaped or not. */
	private function holds(span: Span, code: Int): Bool {
		return HxStringEscape.decode(_source.substring(span.from, span.to)).exists(char -> char.code == code);
	}

	/** What `node` calls `method` on, or null when it is no such call. */
	private function receiverOf(node: QueryNode, method: String): Null<QueryNode> {
		final call: Null<MethodCall> = node.kind == _shape.callKind ? NodeShape.methodCall(node, _shape.fieldAccessKind) : null;
		return call?.method == method ? call?.receiver : null;
	}

	/** Whether `path` is a document, which code may point a reader at; any other file is named only to be used. */
	public static function isDocument(path: String): Bool {
		return Path.extension(path) == DOCUMENT;
	}

	/** `source` without the strings that only point at a document; the whole of it when it does not parse. */
	public static function without(source: String): String {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final strings: Null<StringFoldSupport> = plugin.stringFoldSupport();
		final root: Null<QueryNode> = try plugin.parseFile(source) catch (exception: Exception) null;
		return strings == null || root == null ? source : new DocPointers(source, root, plugin.refShape(), strings).cut();
	}

}
