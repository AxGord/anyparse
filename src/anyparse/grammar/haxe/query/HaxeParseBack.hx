package anyparse.grammar.haxe.query;

import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin;
import anyparse.query.MemberKinds;
import anyparse.runtime.ParseError;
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

/**
 * The parse-back check of a Haxe construct a `HaxeConstructs` method built: the one answer to "does this text parse back
 * to exactly the Haxe construct asked for". The text is parsed by the grammar inside a host made for its kind and refused
 * unless it parses to one node of the expected kind covering the whole text, not a regrouping of its parts; the kind lists
 * here name the node each construct projects as.
 */
@:nullSafety(Strict)
final class HaxeParseBack {

	public static final CALL: Array<String> = ['Call'];
	public static final FIELD_ACCESS: Array<String> = ['FieldAccess'];
	public static final LAMBDA: Array<String> = ['ThinArrow', 'ThinParenLambdaExpr'];
	public static final RETURN: Array<String> = ['ReturnStmt'];
	public static final IMPORT: Array<String> = ['ImportDecl', 'ImportWildDecl', 'ImportAliasDecl', 'ImportAliasInDecl'];
	public static final USING: Array<String> = ['UsingDecl'];
	public static final CONSTANT: Array<String> = ['FinalMember'];
	public static final VARIABLE: Array<String> = ['VarMember'];
	public static final METHOD: Array<String> = ['FnMember'];
	public static final VOID_RETURN: Array<String> = ['VoidReturnStmt'];
	public static final CONTINUE: Array<String> = ['ContinueStmt'];
	public static final IF: Array<String> = ['IfStmt'];
	public static final FOR: Array<String> = ['ForStmt'];
	public static final BLOCK: Array<String> = ['BlockStmt'];
	public static final EXPRESSION_STATEMENT: Array<String> = ['ExprStmt'];
	public static final ASSIGN: Array<String> = ['Assign'];
	public static final COMPOUND_ASSIGN: Array<String> = ['AddAssign', 'SubAssign', 'MulAssign', 'DivAssign', 'ModAssign'];
	public static final LOCAL_CONSTANT: Array<String> = ['FinalStmt'];
	public static final LOCAL_VARIABLE: Array<String> = ['VarStmt'];
	public static final NAME: Array<String> = ['IdentExpr'];
	public static final INTERVAL: Array<String> = ['Interval'];
	public static final ARRAY: Array<String> = ['ArrayExpr'];
	public static final BOOLEAN: Array<String> = ['BoolLit'];
	public static final EXTENDS: Array<String> = ['ExtendsClause'];
	public static final IMPLEMENTS: Array<String> = ['ImplementsClause'];
	public static final CLASS: Array<String> = ['ClassDecl'];
	public static final INTERFACE: Array<String> = ['InterfaceDecl'];
	public static final PARAMETER: Array<String> = ['Required'];
	public static final TYPEDEF: Array<String> = ['TypedefDecl'];
	public static final STRUCTURE_LITERAL: Array<String> = ['ObjectLit'];
	public static final INSTANTIATION: Array<String> = ['NewExpr'];
	public static final NULL_COALESCE: Array<String> = ['NullCoal'];

	private final _plugin: GrammarPlugin;

	public function new(plugin: GrammarPlugin) {
		_plugin = plugin;
	}

	/** Where the last identifier `name` stands in `text`, a `kind` that parses; null when `text` does not parse or holds none. */
	public inline function nameSpan(text: String, kind: ConstructKind, name: String): Null<Span> {
		return namedSpan(text, kind, name, NAME);
	}

	/** `text` as a construct of `kind` when it parses to exactly one: a type the grammar reads whole, else one node covering it. */
	public function whole(text: String, kind: ConstructKind): Null<Built> {
		if (kind == TypeExpr) return _plugin.typeSyntax(text) == null ? null : new Built(text, kind);
		if (kind == Statements) {
			final run: String = text.rtrim();
			return run.trim() != '' && HaxeNodes.countOf(run) != null ? new Built(run, kind) : null;
		}
		if (kind == Members) return fills(text, kind) != null ? new Built(text, kind) : null;
		if (kind == StructureField) return HaxeDeclarationNodes.structureFieldOf(text) == null ? null : new Built(text, kind);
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
				? new Built(text, kind)
				: null;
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
		final host: Host = hostOf(kind);
		final tree: QueryNode = try
			_plugin.parseFile(host.before + text + host.after)
		catch (exception: ParseError)
			return null
		catch (exception: Exception)
			return null;
		final from: Int = host.before.length;
		final to: Int = from + text.length;
		var holder: QueryNode = tree;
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
	 * The nodes `text` holds inside the one declaration of its host, comments between them being trivia; null when it does
	 * not parse there, holds none, or a node crosses its edge.
	 */
	private function fills(text: String, kind: ConstructKind): Null<Array<QueryNode>> {
		final host: Host = hostOf(kind);
		// A parse error is an exception like any other here: either way the text holds no run.
		final tree: QueryNode = try _plugin.parseFile(host.before + text + host.after) catch (exception: Exception) return null;
		final from: Int = host.before.length;
		final to: Int = from + text.length;
		final holder: Null<QueryNode> = tree.children.length == 1 ? tree.children[0] : null;
		final inside: Array<QueryNode> = holder == null ? [] : holder.children.filter(child -> endOf(child) > from && startOf(child) < to);
		return inside.length != 0 && inside.foreach(child -> startOf(child) >= from && endOf(child) <= to) ? inside : null;
	}

	/** The tokens the one node `text` parses to carries itself, as `text` spells them; none when it is not exactly one node. */
	private function tokensOf(text: String, kind: ConstructKind): Array<String> {
		final nodes: Null<Array<QueryNode>> = slot(text, kind);
		final offset: Int = hostOf(kind).before.length;
		return nodes != null && nodes.length == 1 ? nodes[0].tokenSpans().map(t -> text.substring(t.from - offset, t.to - offset)) : [];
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
