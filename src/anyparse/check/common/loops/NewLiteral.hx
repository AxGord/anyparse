package anyparse.check.common.loops;

import anyparse.check.scan.CollectionPosition;
import anyparse.query.Constructs;
import anyparse.query.SymbolIndex;

/**
 * A `new` node and the node it directly stands in.
 */
private typedef Site = { final node: QueryNode; final parent: QueryNode; }

/**
 * Shared engine for the collection-literal checks (`prefer-array-literal`, `prefer-map-literal`): each flags an empty-argument
 * `new <typeName>()` the `[]` literal replaces. The report is always correct; the fix writes `[]` only where the position gives it the
 * constructed type (`CollectionPosition`) — an unannotated `var m = new Map<K, V>()` would become an array.
 *
 * Driven by `RefShape.newExprKind` (unset → no-op). The constructed type is matched on the node `name`, per the convention that a type
 * name is a node value and not a grammar kind. Only an empty argument list `()` counts, so a parseable but non-compiling
 * `new Array(x)` never silently drops `x`. A matched node is not descended into.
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
	 * Rewrite each flagged `new <typeName>()` to the `[]` literal where its position gives the literal that type; every other finding
	 * gets its `declineReason`.
	 */
	public static function fix(
		source: String, violations: Array<Violation>, plugin: GrammarPlugin, typeName: String, rule: String, ?symbolIndex: SymbolIndex
	): Array<FixEdit> {
		final shape: RefShape = plugin.refShape();
		final empty: Null<Built> = plugin.constructs()?.arrayOf([]);
		return empty == null || violations.length == 0
			? []
			: RunScan.editsWith(plugin, source, shape.newExprKind, (tree, newExprKind) -> {
				final sites: Map<String, Site> = [];
				index(tree, newExprKind, sites);
				final resolution: Null<SymbolIndex> = IndexScope.resolutionIndexOf(plugin) ?? symbolIndex;
				final positions: Null<CollectionPosition> = resolution == null
					? null : CollectionPosition.forFile(plugin, RunScan.oneFile(violations, rule), source, tree, resolution);
				final edits: Array<{ span: Span, text: String }> = [];
				for (v in violations) {
					final span: Null<Span> = v.span;
					final site: Null<Site> = span == null ? null : sites['${span.from}:${span.to}'];
					if (span == null || site == null) continue;
					final position: LiteralPosition = positions?.of(site.node, typeName) ?? Silent;
					final decline: Null<String> = declineOf(site.parent, position, source, shape, typeName);
					if (decline == null)
						edits.push({ span: span, text: empty.text })
					else
						v.declineReason = decline;
				}
				return edits;
			});
	}

	/**
	 * The type hint of the declaration `decl` (its `QueryNode.type` slot), which a `new` directly in it initializes; null when it
	 * writes none. A cast or a type check carries a type slot too, and is no declaration. PUBLIC because `prefer-map-type` asks the
	 * same of its bare `new IntMap()` arm, which rewrites the constructed NAME rather than collapsing to `[]`.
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

	/**
	 * Every `new` node under `node` with the node it stands in, by its `from:to` span key: `fix` reads what a flagged one stands in.
	 */
	private static function index(node: QueryNode, newExprKind: String, sites: Map<String, Site>): Void {
		for (c in node.children) {
			final span: Null<Span> = c.span;
			final site: Site = { node: c, parent: node };
			if (c.kind == newExprKind && span != null) sites['${span.from}:${span.to}'] = site;
			index(c, newExprKind, sites);
		}
	}

	/**
	 * Why `[]` cannot stand for a construction directly in `parent`, at `position`; null where it can. A declaration written
	 * with a type keeps the literal of whatever type it names, unless that type says nothing of its value.
	 */
	private static function declineOf(
		parent: QueryNode, position: LiteralPosition, source: String, shape: RefShape, typeName: String
	): Null<String> {
		final hinted: Bool = pinningTypeHint(source, parent, shape.typedCastKinds ?? []) != null;
		return switch position {
			case Gives: null;
			case Expects(type, erases) if (!hinted || erases):
				'the type expected here, $type, is not known to be the $typeName constructed: [] would be of another type';
			case Expects(_, _): null;
			case IndexWrite: 'an index write of this container gives [] no expected type: the compiler reads it as an array';
			case SetCall: 'this set is to be an index write (prefer-index-access), which gives [] no expected type';
			case Silent if (hinted): null;
			case Silent if (parent.kind == shape.assignKind): 'the type of the assigned target is not known to be $typeName';
			case Silent if ((shape.localDeclKinds ?? []).concat(shape.fieldDeclKinds ?? []).contains(parent.kind)):
				'the declaration writes no type, and [] does not say what it holds';
			case Silent: 'neither a written type nor the signature of a resolved callee gives [] its type here';
		}
	}

}
