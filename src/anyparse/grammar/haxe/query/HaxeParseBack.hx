package anyparse.grammar.haxe.query;

import anyparse.query.CondRegionScan;
import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin;
import anyparse.query.MemberKinds;
import haxe.Exception;

using StringTools;
using Lambda;

/**
 * The text around a construct that makes it a whole file of the grammar, and for a construct that may carry annotations ahead
 * of it the node kinds it is; a construct that is a `run` holds any number of them.
 */
private typedef Host = {
	final before: String;
	final after: String;
	final ?roots: Array<String>;
	final ?run: Bool;
}

/** A construct parsed inside its host: the whole file's `source` and `tree`, and where in it the construct stands. */
private typedef Hosted = { final source: String; final tree: QueryNode; final at: Span; };

/**
 * The parse-back check of a Haxe construct a `HaxeConstructs` method built: the one answer to "does this text parse back
 * to exactly the Haxe construct asked for". The text is parsed by the grammar inside a host made for its kind and refused
 * unless it parses to one node of the expected kind covering the whole text, not a regrouping of its parts; the kind lists
 * here name the node each construct projects as.
 */
@:nullSafety(Strict) final class HaxeParseBack {

	private final _plugin: GrammarPlugin;

	public function new(plugin: GrammarPlugin) {
		_plugin = plugin;
	}

	/** Where the last identifier `name` stands in `text`, a `kind` that parses; null when `text` does not parse or holds none. */
	public inline function nameSpan(text: String, kind: ConstructKind, name: String): Null<Span> {
		return namedSpan(text, kind, name, HaxeParseBackKinds.NAME);
	}

	/** `text` as a construct of `kind` when it parses to exactly one: a type the grammar reads whole, else one node covering it. */
	public function whole(text: String, kind: ConstructKind): Null<Built> {
		switch kind {
			case TypeExpr:
				return _plugin.typeSyntax(text) == null ? null : new Built(text, kind);
			case Statements:
				final run: String = text.rtrim();
				return run.trim() != '' && HaxeNodes.countOf(run) != null ? new Built(run, kind) : null;
			case Members:
				return fills(text, kind) != null ? new Built(text, kind) : null;
			case StructureField:
				return HaxeDeclarationNodes.structureFieldOf(text) == null ? null : new Built(text, kind);
			case null, _:
		}
		final host: Host = hostOf(kind);
		final roots: Null<Array<String>> = host.roots;
		if (roots != null) {
			// The comments opening or closing the construct are trivia, so its first node need not start the text.
			final found: Null<Array<QueryNode>> = fills(text, kind);
			final last: Int = (found?.length ?? 0) - 1;
			return found != null && last >= 0
				&& roots.contains(found[last].kind)
				&& found.slice(0, last)
					.foreach(node -> MemberKinds.META_KINDS.contains(node.kind) || (host.run == true && roots.contains(node.kind)))
				? new Built(text, kind) : null;
		}
		final nodes: Null<Array<QueryNode>> = slot(text, kind);
		return nodes != null && nodes.length == 1 ? new Built(text, kind) : null;
	}

	/** `text` as a construct of `kind` when it parses to ONE node of `kinds` covering it, not to a regrouping of its parts. */
	public function rooted(text: String, kind: ConstructKind, kinds: Array<String>): Null<Built> {
		final nodes: Null<Array<QueryNode>> = slot(text, kind);
		return nodes != null && nodes.length == 1 && kinds.contains(nodes[0].kind) ? new Built(text, kind) : null;
	}

	/** `text` as a member of `kinds` carrying `modifiers` modifiers when it parses to exactly that. */
	public function declared(text: String, kinds: Array<String>, modifiers: Int): Null<Built> {
		final nodes: Null<Array<QueryNode>> = slot(text, Member);
		if (nodes == null || nodes.length != modifiers + 1 || !kinds.contains(nodes[modifiers].kind)) return null;
		for (i in 0...modifiers) if (!isModifier(nodes[i])) return null;
		return new Built(text, Member);
	}

	public function isModifier(node: QueryNode): Bool {
		return _plugin.refShape().modifierKinds?.contains(node.kind) == true;
	}

	/**
	 * The nodes `text` parses to inside a host for `kind`, when they cover it exactly: the outermost node spanning it alone,
	 * else the children of the deepest node holding it — null when the host does not parse or a node crosses its edge.
	 */
	public function slot(text: String, kind: ConstructKind): Null<Array<QueryNode>> {
		final read: Hosted = hosted(text, kind) ?? return null;
		final from: Int = read.at.from;
		final to: Int = read.at.to;
		var holder: QueryNode = read.tree;
		while (true) {
			final next: Null<QueryNode> = holder.children.find(child -> startOf(child) <= from && endOf(child) >= to);
			if (next == null) break;
			if (spans(next, from, to)) return [next];
			holder = next;
		}
		final inside: Array<QueryNode> = holder.children.filter(child -> endOf(child) > from && startOf(child) < to);
		return inside.length != 0
			&& inside.foreach(child -> startOf(child) >= from && endOf(child) <= to)
			&& (startOf(inside[0]) == from && endOf(inside[inside.length - 1]) == to)
			? inside : null;
	}

	/** The first keyword or delimiter the one node `text` parses to matched, as `text` spells it; null when there is none. */
	public function opening(text: String, kind: ConstructKind): Null<String> {
		final tokens: Array<String> = tokensOf(text, kind);
		return tokens.length == 0 ? null : tokens[0];
	}

	/**
	 * The last keyword or delimiter the one node `text` parses to matched, as `text` spells it; null when there is none.
	 */
	public function closing(text: String, kind: ConstructKind): Null<String> {
		return tokensOf(text, kind).pop();
	}

	/** Where the last node of `kinds` named `name` stands in `text`, a `kind` that parses; null when it does not parse or holds none. */
	public function namedSpan(text: String, kind: ConstructKind, name: String, kinds: Array<String>): Null<Span> {
		final nodes: Null<Array<QueryNode>> = slot(text, kind);
		final found: Null<Span> = nodes == null ? null : lastNamed(nodes, name, kinds);
		final offset: Int = hostOf(kind).before.length;
		return found == null ? null : new Span(found.from - offset, found.to - offset);
	}

	/**
	 * The first token between the opening and closing one of the one node `text` parses to, as `text` spells it; null when there is
	 * none.
	 */
	public function inner(text: String, kind: ConstructKind): Null<String> {
		final tokens: Array<String> = tokensOf(text, kind);
		return tokens.length < 3 ? null : tokens[1];
	}

	/**
	 * The conditional-compilation regions of `text`, a `kind`, whose branches the grammar holds as raw text; null when it does not parse.
	 */
	public function rawRegions(text: String, kind: ConstructKind): Null<Array<Span>> {
		final read: Hosted = hosted(text, kind) ?? return null;
		return CondRegionScan.opaqueCondRegions(read.tree, read.source, _plugin.refShape())
			.map(found -> new Span(found.region.from - read.at.from, found.region.to - read.at.from));
	}

	/**
	 * The nodes `text` holds inside the one declaration of its host, comments between them being trivia; null when it does
	 * not parse there, holds none, or a node crosses its edge.
	 */
	private function fills(text: String, kind: ConstructKind): Null<Array<QueryNode>> {
		final read: Hosted = hosted(text, kind) ?? return null;
		final holder: Null<QueryNode> = read.tree.children.length == 1 ? read.tree.children[0] : null;
		final from: Int = read.at.from;
		final to: Int = read.at.to;
		final inside: Array<QueryNode> = holder == null ? [] : holder.children.filter(child -> endOf(child) > from && startOf(child) < to);
		return inside.length != 0 && inside.foreach(child -> startOf(child) >= from && endOf(child) <= to) ? inside : null;
	}

	/** The tokens the one node `text` parses to carries itself, as `text` spells them; none when it is not exactly one node. */
	private function tokensOf(text: String, kind: ConstructKind): Array<String> {
		final nodes: Null<Array<QueryNode>> = slot(text, kind);
		final offset: Int = hostOf(kind).before.length;
		return nodes != null && nodes.length == 1 ? nodes[0].tokenSpans().map(t -> text.substring(t.from - offset, t.to - offset)) : [];
	}

	/**
	 * `text` parsed inside the host of its `kind`; null when it does not parse, a parse error being an exception like any other here.
	 */
	private function hosted(text: String, kind: ConstructKind): Null<Hosted> {
		final host: Host = hostOf(kind);
		final from: Int = host.before.length;
		final source: String = host.before + text + host.after;
		return try
			{ source: source, tree: _plugin.parseFile(source), at: new Span(from, from + text.length) }
		catch (exception: Exception)
			null;
	}

	private static inline function startOf(node: QueryNode): Int {
		return node.span?.from ?? -1;
	}

	private static inline function endOf(node: QueryNode): Int {
		return node.span?.to ?? -1;
	}

	/** The text around a construct of `kind` that makes it a whole file. */
	private static function hostOf(kind: ConstructKind): Host {
		return switch kind {
			case Expression: { before: 'class _C { static final _v = ', after: '; }' };
			case Statement, Statements: { before: 'class _C { static function _f() { ', after: ' } }' };
			case Member: { before: 'class _C { ', after: ' }' };
			case Members: { before: 'class _C {\n', after: '\n}' };
			// A header clause's node reaches up to the body, so the body follows it at once.
			case HeritageClause: { before: 'class _C ', after: '{}' };
			case ModifierSet, Annotation: { before: 'class _C { ', after: ' var _v; }' };
			case Interpolation: { before: "class _C { static final _v = '", after: "'; }" };
			case CatchHead: { before: HaxeCatchHead.BEFORE, after: HaxeCatchHead.AFTER };
			case ParameterDeclaration: { before: 'class _C { function _f(', after: ') {} }' };
			// A short field's node reaches over the layout after it, so the structure closes at once.
			case StructureField:
				{ before: 'typedef _T = {', after: '}', roots: ['Required', 'Optional', 'VarField', 'FinalField', 'FnField'] };
			// A case's line comment would swallow the closing brace on its line.
			case Case, Cases: {
				before: 'enum _E {\n',
				after: '\n}',
				roots: ['SimpleCtor', 'ParamCtor'],
				run: kind == Cases
			};
			case Import, TypeExpr, TypeDeclaration, Module: { before: '', after: '' };
		};
	}

	private static function spans(node: QueryNode, from: Int, to: Int): Bool {
		return startOf(node) == from && endOf(node) == to;
	}

	/** The span of the last node of `nodes`, or beneath them, of `kinds` and named `name`, in document order. */
	private static function lastNamed(nodes: Array<QueryNode>, name: String, kinds: Array<String>): Null<Span> {
		var found: Null<Span> = null;
		for (node in nodes) {
			final inner: Null<Span> = lastNamed(node.children, name, kinds);
			if (inner != null)
				found = inner;
			else if (kinds.contains(node.kind) && node.name == name)
				found = node.span;
		}
		return found;
	}

}
