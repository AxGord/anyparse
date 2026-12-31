package anyparse.check.common.loops;

import anyparse.check.scan.IndexWriteLiteral;
import anyparse.query.Constructs;
import anyparse.query.SymbolIndex;
import anyparse.query.TypeResolver;
import anyparse.query.TypeSyntax.TypeSyntaxReader;

/** One file of a fix, as the type of an assignment target is read in it. */
private typedef TargetScope = {
	final shape: RefShape;
	final tree: QueryNode;
	final symbolIndex: Null<SymbolIndex>;
	final declaredTypeSources: () -> Map<Int, String>;
	final typeName: String;
	final typeSyntax: TypeSyntaxReader;
	final typeOf: (QueryNode) -> Null<String>;
	final indexWrites: IndexWriteLiteral;
}

/**
 * Shared engine for the collection-literal checks (`prefer-array-literal`,
 * `prefer-map-literal`): each flags an empty-argument `new <typeName>()` that the
 * `[]` literal replaces, and rewrites it to `[]`. `Severity.Info` (a modernization
 * cleanup).
 *
 * The element type survives through the annotation on the assignment target — the
 * convention these checks assume — so `var xs:Array<Int> = new Array()` becomes
 * `var xs:Array<Int> = []`. What `[]` cannot recover is an unannotated target whose only
 * type source is the construction itself: `var xs = new Array<Int>()` loses its element
 * type, and worse, an unannotated `var m = new Map<K, V>()` would become an Array (`[]`
 * infers `Array`, not `Map`). The check has no type information to detect either, so the
 * `--fix` on such a target is left to the human to confirm. The report is always correct
 * (the construction IS replaceable); only the unannotated-target rewrite carries this
 * caveat.
 *
 * ## Grammar-agnostic
 *
 * Driven by `RefShape.newExprKind` (unset → no-op). The constructed type (`Array` /
 * `Map`) is matched on the node `name`, not a kind — per the convention that a literal
 * type name is a node value, not a grammar kind. A node is replaceable only when its
 * source ends in `()` (an empty argument list), so a parseable-but-non-compiling
 * `new Array(x)` never silently drops `x`. The matched node is flagged and not descended
 * into.
 */
@:nullSafety(Strict) final class NewLiteral {

	public static function run(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, typeName: String, rule: String, message: String
	): Array<Violation> {
		return RunScan.collectWith(
			files, plugin, plugin.refShape().newExprKind,
			(entry, tree, newExprKind, violations) -> walk(violations, entry.file, entry.source, tree, newExprKind, typeName, rule, message)
		);
	}

	/**
	 * Rewrite each flagged `new <typeName>()` to the `[]` literal — but only where a written type or the assignment target
	 * gives the literal that type; every other finding gets its `declineReason`.
	 */
	public static function fix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, typeName: String, rule: String, ?symbolIndex: SymbolIndex
	): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final empty: Null<Built> = plugin.constructs()?.arrayOf([]);
		return empty == null || violations.length == 0
			? []
			: RunScan.editsWith(plugin, source, shape.newExprKind, (tree, newExprKind) -> {
				final parentByKey: Map<String, QueryNode> = [];
				index(tree, newExprKind, parentByKey);
				final resolution: Null<SymbolIndex> = IndexScope.resolutionIndexOf(plugin) ?? symbolIndex;
				final scope: TargetScope = {
					shape: shape,
					tree: tree,
					symbolIndex: symbolIndex,
					// Resolved lazily, so a file whose findings are all annotated declarations never pays for the parse.
					declaredTypeSources: TypeResolver.memoizedDeclaredTypeSources(plugin, source),
					typeName: typeName,
					typeSyntax: plugin.typeSyntax,
					typeOf: LoopScan.lazyPathTypes(source, plugin, tree, RunScan.oneFile(violations, rule), () -> resolution),
					indexWrites: new IndexWriteLiteral(plugin, () -> resolution)
				};
				final edits: Array<{ span: Span, text: String }> = [];
				for (v in violations) {
					final span: Null<Span> = v.span;
					if (span == null) continue;
					final parent: Null<QueryNode> = parentByKey['${span.from}:${span.to}'];
					if (parent == null) continue;
					final decline: Null<String> = declineOf(parent, source, scope);
					if (decline == null)
						edits.push({ span: span, text: empty.text })
					else
						v.declineReason = decline;
				}
				return edits;
			});
	}

	/**
	 * The annotation that PINS a `new` node whose parent is `decl` — the type hint of the declaration it
	 * directly initializes, `decl`'s `QueryNode.type` slot — or null when there is none: the only context
	 * where `[]` safely preserves the intended type. `[]` infers `Array`, so an unannotated
	 * `var m = new Map()` rewritten to `var m = []` silently becomes an `Array` (and no longer compiles
	 * once used as a map), and an unannotated `var xs = new Array<Int>()` loses its `<Int>`. A cast or a
	 * type check carries a type slot too, and pins nothing: `cast(new Map(), T)` stays a finding, as do
	 * an argument / return / element position, an assignment to an lvalue typed elsewhere, and a later
	 * declarator in a multi-variable declaration (its own node, with no annotation of its own).
	 *
	 * PUBLIC because the same question — does an annotation pin the constructed type? — gates
	 * `prefer-map-type`'s bare `new IntMap()` arm, which rewrites the constructed NAME rather
	 * than collapsing to `[]` and reads the hint itself.
	 */
	public static function pinningTypeHint(source: String, decl: QueryNode, typedCastKinds: Array<String>): Null<String> {
		final type: Null<Span> = decl.type?.span;
		return type == null || typedCastKinds.contains(decl.kind) ? null : source.substring(type.from, type.to);
	}

	private static function walk(
		out: Array<Violation>, file: String, source: String, node: QueryNode, newExprKind: String, typeName: String, rule: String,
		message: String
	): Void {
		if (matches(node, source, newExprKind, typeName)) {
			final span: Null<Span> = node.span;
			if (span != null) {
				out.push({
					file: file,
					span: span,
					rule: rule,
					severity: Severity.Info,
					message: message
				});
				return;
			}
		}
		for (c in node.children) walk(out, file, source, c, newExprKind, typeName, rule, message);
	}

	/** Whether `node` is a `new <typeName>()` with an empty argument list (source ends in `()`). */
	private static function matches(node: QueryNode, source: String, newExprKind: String, typeName: String): Bool {
		if (node.kind != newExprKind || node.name != typeName) return false;
		final span: Null<Span> = node.span;
		return span != null && source.substring(span.from, span.to).rtrim().endsWith('()');
	}

	/** The parent of every `new` node under `node`, by the node's `from:to` span key: `fix` reads what a flagged one stands in. */
	private static function index(node: QueryNode, newExprKind: String, parentByKey: Map<String, QueryNode>): Void {
		for (c in node.children) {
			final span: Null<Span> = c.span;
			if (c.kind == newExprKind && span != null) parentByKey['${span.from}:${span.to}'] = node;
			index(c, newExprKind, parentByKey);
		}
	}

	/**
	 * What `[]` assigned to `target` is, where the constructed type is wanted. An index target is asked of the container's index
	 * write (`IndexWriteLiteral`). Any other pins the literal by its DECLARATION: a bare identifier — resolved to its own-class
	 * field / parameter / typed local via `TypeResolver.identDeclaredTypeSource` — or `this.<field>`, resolved to the enclosing
	 * type's member via the cross-file `SymbolIndex` (`memberTypeSourceOf`). Any other lvalue, an unresolved / unannotated
	 * binding, or one declared with another type is unproven — never guessing across a type the resolvers cannot prove.
	 */
	private static function targetLiteral(target: QueryNode, s: TargetScope): EmptyLiteral {
		if (target.kind == s.shape.indexAccessKind) return s.indexWrites.empty(target, s.typeName, s.typeOf);
		final written: Null<String> = lvalueTypeSource(target, s);
		return written != null && NominalTypes.outerNominalOf(written, s.typeSyntax) == s.typeName ? Typed : Unproven;
	}

	/**
	 * The declared type SOURCE of an assignment lvalue, or null when it cannot be soundly
	 * resolved. A bare identifier resolves through `TypeResolver.identDeclaredTypeSource`
	 * (own-field / parameter / typed-local, shadow-guarded); a `this.<field>` access resolves
	 * to the enclosing type's member via the `SymbolIndex` (`memberTypeSourceOf`). Every other
	 * lvalue shape — including a field access on another receiver or a static `Type.field` —
	 * yields null.
	 */
	private static function lvalueTypeSource(lval: QueryNode, s: TargetScope): Null<String> {
		final identKind: Null<String> = s.shape.identKind;
		final faKind: Null<String> = s.shape.fieldAccessKind;
		if (identKind != null && lval.kind == identKind)
			return TypeResolver.identDeclaredTypeSource(lval, s.shape, s.tree, s.declaredTypeSources, false);
		if (faKind == null || identKind == null || lval.kind != faKind || lval.children.length != 1) return null;
		final recv: QueryNode = lval.children[0];
		final member: Null<String> = lval.name;
		final at: Null<Span> = lval.span;
		if (member == null || at == null || recv.name != 'this') return null;
		final enclosing: Null<String> = TypeResolver.enclosingTypeName(s.tree, at);
		return enclosing == null ? null : s.symbolIndex?.typing.members.memberTypeSourceOf(enclosing, member);
	}

	/** Why `[]` cannot stand for the construction `node`, a child of `parent`; null where it can. */
	private static function declineOf(parent: QueryNode, source: String, s: TargetScope): Null<String> {
		if (pinningTypeHint(source, parent, s.shape.typedCastKinds ?? []) != null) return null;
		if (parent.kind == s.shape.assignKind) return switch targetLiteral(parent.children[0], s) {
			case Typed: null;
			case Untyped: 'an index write of this container gives [] no expected type: the compiler reads it as an array';
			case Unproven: 'the type of the assigned target is not known to be ${s.typeName}';
		}
		final declares: Bool = (s.shape.localDeclKinds ?? []).concat(s.shape.fieldDeclKinds ?? []).contains(parent.kind);
		return declares
			? 'the declaration writes no type, and [] does not say what it holds'
			: 'neither a written declaration nor an assignment target gives [] its type here';
	}

}
