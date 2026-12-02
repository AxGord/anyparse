package anyparse.check.common.control;

import anyparse.check.Check.RiskyFix;
import anyparse.query.BinderScan;
import anyparse.query.Constructs;
import anyparse.query.ElementSpan;
import anyparse.query.IndexScope;
import anyparse.query.LexicalRegions;
import anyparse.query.MemberKinds;
import anyparse.query.NominalTypes;
import anyparse.query.SymbolIndex;
import anyparse.util.Compare;

using StringTools;

/** The resolved seams `PreferArrayPattern` reads in both `run` and `fix`. */
private typedef Seams = {
	final andKind: String;
	final eqKind: String;
	final indexKind: String;
	final fieldAccessKind: String;
	final identKind: String;
	final sizeNames: Array<String>;
	final numberKinds: Array<String>;
	final arrayTypes: Array<String>;
	final returnKinds: Array<String>;
	final assignKind: Null<String>;
	final declKinds: Array<String>;
	final lambdaKinds: Array<String>;
	final functionKinds: Array<String>;
	final writeKinds: Array<String>;
	final shape: RefShape;
};

/** A read of an element of the tested list inside the rest of the conjunction, and the element's position. */
private typedef ElementRead = { final span: Span; final at: Int; };

/** A foldable conjunction: its span, the list it tests, the rest after the length test, the element reads there and their names. */
private typedef Site = {
	final span: Span;
	final subject: QueryNode;
	final rest: Span;
	final reads: Array<ElementRead>;
	final binders: Array<String>;
};

/** An exact-length test of a list: the list and the length it asks for. */
private typedef LengthTest = { final subject: QueryNode; final count: Int; };

/**
 * Flags a value conjunction that opens with an exact-length test of a list and goes on to read its elements by constant
 * index — `return a.length == 1 && a[0].x == k && a[0].y == m;` — which a list pattern says once:
 * `return switch a { case [only]: only.x == k && only.y == m; case _: false; };`. The gain is reading: the element gets a
 * name and the length test and its reads become one shape. `Severity.Info`, with a RISKY autofix that a configured
 * `compilerOracle` typechecks.
 *
 * Only a WHOLE value is folded — a returned value, an assigned value, a declaration's initializer or a lambda's body — whose
 * FIRST conjunct is the test, so dropping the test changes no other operand's evaluation; an `if` condition or a test in
 * the middle of a chain is left alone. The list is a pure access path (names and field reads, no call: the switch reads
 * it once where the source reads it several times) whose type the grammar names an array (`RefShape.arrayTypeNames`),
 * read by constant index inside the length at least twice in the rest, never by another index, and never so outside the
 * conjunction in its function. The rest writes nothing and binds no name the access path starts with: a lambda's own `p`
 * would make its `p[0]` another list's element under the same text. The element names (`only`; `first`, `second`) take a
 * number when the file already carries the name anywhere, so no binder shadows or captures a name the rest reads.
 *
 * ## Grammar-agnostic
 *
 * Driven by `RefShape.logicalAndKind`, `eqKind`, `indexAccessKind`, `fieldAccessKind`, `sizeFieldNames`,
 * `numericLiteralKinds` and `arrayTypeNames` (any unset: no-op) plus the value-slot kinds; the switch is built by the
 * grammar's `Constructs.listMatch`, so a grammar with no list pattern gets findings and no edit.
 */
@:nullSafety(Strict)
final class PreferArrayPattern extends RuleBase implements RiskyFix {

	private static inline final RULE_ID: String = 'prefer-array-pattern';

	/** What `integerOf` answers for a node that spells no plain decimal integer: below every length and position. */
	private static inline final NOT_AN_INTEGER: Int = -1;

	/** A single element read gains nothing from a name. */
	private static inline final MIN_READS: Int = 2;

	/** The first number a taken element name is retried with. */
	private static inline final FRESH_FIRST: Int = 2;

	/** The number past the last a taken element name is retried with. */
	private static inline final FRESH_LIMIT: Int = 10;

	/** The element names of a one-element and a two-element list, indexed by the length less one. */
	private static final BINDERS: Array<Array<String>> = [['only'], ['first', 'second']];

	public function new() {
		super(
			RULE_ID, 'a length test of a list followed by reads of its elements by index, replaceable with a list pattern',
			RuleCategory.Control
		);
	}

	public function run(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin): Array<Violation> {
		final index: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex(files, plugin);
		return RunScan.collectWith(files, plugin, seamsOf(plugin.refShape()), (entry, tree, seams, out) -> {
			for (site in proved(tree, entry.file, entry.source, plugin, seams, index())) out.push({
				file: entry.file,
				span: site.span,
				rule: RULE_ID,
				severity: Severity.Info,
				message: 'this length test and the element reads after it can be one list pattern naming ${site.binders.join(', ')}'
			});
		});
	}

	/** Rewrite each flagged conjunction to a match of the list against the pattern of its length. */
	public function fix(source: String, violations: Array<Violation>, plugin: GrammarPlugin, ?index: SymbolIndex): Array<FixEdit> {
		final build: Null<Constructs> = plugin.constructs();
		if (build == null || violations.length == 0) return [];
		final made: Constructs = build;
		final file: String = RunScan.oneFile(violations, RULE_ID);
		final wanted: Array<String> = violations.map(v -> keyOf(v.span));
		final scope: () -> Null<SymbolIndex> = IndexScope.lazySymbolIndex([{ file: file, source: source }], plugin, index);
		return RunScan.editsWith(plugin, source, seamsOf(plugin.refShape()), (tree, seams) -> {
			final edits: Array<FixEdit> = [];
			for (site in proved(tree, file, source, plugin, seams, scope())) {
				final edit: Null<FixEdit> = wanted.contains(keyOf(site.span)) ? rewrite(site, source, made) : null;
				if (edit != null) edits.push(edit);
			}
			return edits;
		});
	}

	/** The sites of `tree` whose list the typing proves an array. */
	private static function proved(
		tree: QueryNode, file: String, source: String, plugin: GrammarPlugin, s: Seams, index: Null<SymbolIndex>
	): Array<Site> {
		final sites: Array<Site> = [];
		collect(tree, null, tree, tree, source, ElementSpan.lazyRegions(source, plugin), s, sites);
		if (sites.length == 0) return sites;
		final nominal: Null<(QueryNode) -> Null<String>> = CheckScan.typeNominalResolver(source, plugin, tree, file, index);
		return nominal == null ? [] : sites.filter(site -> s.arrayTypes.contains(nominal(site.subject) ?? ''));
	}

	/** Walk `node` under `parent`, `scope` the nearest function holding it, collecting each foldable value. */
	private static function collect(
		node: QueryNode, parent: Null<QueryNode>, scope: QueryNode, root: QueryNode, source: String, regions: () -> Array<LexRegion>,
		s: Seams, out: Array<Site>
	): Void {
		final site: Null<Site> = parent != null && node.kind == s.andKind && isValueSlot(node, parent, s)
			? siteAt(node, scope, root, source, regions, s)
			: null;
		if (site != null) {
			out.push(site);
			return;
		}
		final inner: QueryNode = s.functionKinds.contains(node.kind) ? node : scope;
		for (c in node.children) collect(c, node, inner, root, source, regions, s, out);
	}

	/** Whether `node` is the whole value `parent` returns, assigns, initializes a declaration with, or a lambda yields. */
	private static function isValueSlot(node: QueryNode, parent: QueryNode, s: Seams): Bool {
		final last: Bool = parent.children[parent.children.length - 1] == node;
		return s.returnKinds.contains(parent.kind)
			|| (parent.kind == s.assignKind && parent.children.length == 2 && last)
			|| ((s.declKinds.contains(parent.kind) || s.lambdaKinds.contains(parent.kind)) && last);
	}

	/** The fold of the conjunction `top`, or null when its first operand is no length test or the rest does not qualify. */
	private static function siteAt(
		top: QueryNode, scope: QueryNode, root: QueryNode, source: String, regions: () -> Array<LexRegion>, s: Seams
	): Null<Site> {
		// `&&` groups to the left, so the first operand is the left leaf and every other operand is a right child on the way.
		var innermost: QueryNode = top;
		final operands: Array<QueryNode> = [];
		while (innermost.children.length == 2) {
			operands.push(innermost.children[1]);
			if (innermost.children[0].kind != s.andKind) break;
			innermost = innermost.children[0];
		}
		final test: Null<LengthTest> = innermost.children.length == 2 ? lengthTest(innermost.children[0], source, s) : null;
		final span: Null<Span> = top.span;
		final restSpan: Null<Span> = innermost.children.length == 2 ? innermost.children[1].span : null;
		if (test == null || span == null || restSpan == null) return null;
		if (LexicalRegions.commentIntersects(span.from, restSpan.from, regions())) return null;
		final reads: Array<ElementRead> = [];
		for (operand in operands)
			if (
				MemberKinds.subtreeContainsAnyKind(operand, s.writeKinds)
				|| rebinds(operand, test.subject, s)
				|| !readsOf(operand, test, source, s, reads)
			)
				return null;
		final binders: Null<Array<String>> = reads.length < MIN_READS || readOutside(scope, test.subject, span, source, s)
			? null
			: freshBinders(BINDERS[test.count - 1], root);
		return binders == null ? null : {
			span: span,
			subject: test.subject,
			rest: new Span(restSpan.from, span.to),
			reads: reads,
			binders: binders
		};
	}

	/** `node` as `<path>.<size> == <n>`, the path a pure access path and `n` a length the fold names elements for. */
	private static function lengthTest(node: QueryNode, source: String, s: Seams): Null<LengthTest> {
		if (node.kind != s.eqKind || node.children.length != 2) return null;
		final size: QueryNode = node.children[0];
		final count: Int = integerOf(node.children[1], source, s);
		final named: Bool = size.kind == s.fieldAccessKind && size.children.length == 1 && s.sizeNames.contains(size.name ?? '');
		if (!named || count < 1 || count > BINDERS.length) return null;
		final subject: QueryNode = size.children[0];
		return NominalTypes.pathOf(subject, s.identKind, s.fieldAccessKind) == null ? null : { subject: subject, count: count };
	}

	/** Collect the reads of the tested list's elements in `node` into `out`; false where the list is indexed by anything else. */
	private static function readsOf(node: QueryNode, test: LengthTest, source: String, s: Seams, out: Array<ElementRead>): Bool {
		if (node.kind != s.indexKind || node.children.length != 2 || !MemberKinds.sameSource(node.children[0], test.subject, source))
			return node.children.foreach(c -> readsOf(c, test, source, s, out));
		final at: Int = integerOf(node.children[1], source, s);
		final span: Null<Span> = at < 0 || at >= test.count ? null : node.span;
		if (span == null) return false;
		final where: Span = span;
		out.push({ span: where, at: at });
		return true;
	}

	/** Whether `scope` indexes the list `subject` names anywhere outside `site`. */
	private static function readOutside(scope: QueryNode, subject: QueryNode, site: Span, source: String, s: Seams): Bool {
		final span: Null<Span> = scope.span;
		final inside: Bool = span != null && span.from >= site.from && span.to <= site.to;
		if (inside) return false;
		final indexed: Bool = scope.kind == s.indexKind && scope.children.length == 2
			&& MemberKinds.sameSource(scope.children[0], subject, source);
		return indexed || scope.children.exists(c -> readOutside(c, subject, site, source, s));
	}

	/** Each of `names`, numbered where `root` already carries it anywhere; null when no number up to the limit is free. */
	private static function freshBinders(names: Array<String>, root: QueryNode): Null<Array<String>> {
		final fresh: Array<String> = [];
		for (name in names) {
			final candidates: Array<String> = [name].concat([ for (k in FRESH_FIRST ... FRESH_LIMIT) '$name$k' ]);
			final free: Null<String> = candidates.find(c -> !MemberKinds.subtreeContainsName(root, c));
			if (free == null) return null;
			fresh.push(free);
		}
		return fresh;
	}

	/** The integer a numeric literal `node` spells in plain decimal, else `NOT_AN_INTEGER`. */
	private static function integerOf(node: QueryNode, source: String, s: Seams): Int {
		final span: Null<Span> = node.span;
		final text: String = span == null || !s.numberKinds.contains(node.kind) ? '' : source.substring(span.from, span.to).trim();
		final value: Null<Int> = Std.parseInt(text);
		return value != null && Std.string(value) == text ? value : NOT_AN_INTEGER;
	}

	/** The match replacing `site`: its rest with each element read put as the element's name, else false. */
	private static function rewrite(site: Site, source: String, build: Constructs): Null<FixEdit> {
		final subjectSpan: Null<Span> = site.subject.span;
		final subject: Null<Built> = subjectSpan == null ? null : build.copied(source, subjectSpan, Expression);
		var matched: Null<Built> = build.copied(source, site.rest, Expression);
		final reads: Array<ElementRead> = site.reads.copy();
		// From the last read to the first, so each read's offset in the rest still holds when it is replaced.
		reads.sort((a, b) -> Compare.compareInt(b.span.from, a.span.from));
		for (read in reads) {
			final name: Null<Built> = build.reference(site.binders[read.at]);
			final part: Span = new Span(read.span.from - site.rest.from, read.span.to - site.rest.from);
			matched = matched == null || name == null
				? null
				: build.substituted(matched.text, new Span(0, matched.text.length), part, name, Expression);
		}
		final otherwise: Null<Built> = build.boolean(false);
		final match: Null<Built> = subject == null || matched == null || otherwise == null
			? null
			: build.listMatch(subject, site.binders, matched, otherwise);
		return match == null ? null : { span: site.span, text: match.text };
	}

	private static function keyOf(span: Null<Span>): String {
		return span == null ? '' : '${span.from}:${span.to}';
	}

	private static function seamsOf(shape: RefShape): Null<Seams> {
		final andKind: Null<String> = shape.logicalAndKind;
		final eqKind: Null<String> = shape.eqKind;
		final indexKind: Null<String> = shape.indexAccessKind;
		final fieldAccessKind: Null<String> = shape.fieldAccessKind;
		final sizeNames: Null<Array<String>> = shape.sizeFieldNames;
		final numberKinds: Null<Array<String>> = shape.numericLiteralKinds;
		final arrayTypes: Null<Array<String>> = shape.arrayTypeNames;
		return andKind == null || eqKind == null || indexKind == null || fieldAccessKind == null || sizeNames == null || numberKinds == null
			|| arrayTypes == null
			? null
			: {
				andKind: andKind,
				eqKind: eqKind,
				indexKind: indexKind,
				fieldAccessKind: fieldAccessKind,
				identKind: shape.identKind,
				sizeNames: sizeNames,
				numberKinds: numberKinds,
				arrayTypes: arrayTypes,
				returnKinds: shape.valueReturnKinds ?? [],
				assignKind: shape.assignKind,
				declKinds: (shape.localDeclKinds ?? []).concat(shape.fieldDeclKinds ?? []),
				lambdaKinds: shape.lambdaKinds ?? [],
				functionKinds: shape.functionKinds ?? [],
				writeKinds: shape.writeParentKinds,
				shape: shape
			};
	}

	/**
	 * Whether `operand` binds the root name of the list's access path anywhere — a lambda or function parameter, a local, a
	 * case capture — so a `root[i]` it reads may be another value than the list's element, though its text is the same.
	 */
	private static function rebinds(operand: QueryNode, subject: QueryNode, s: Seams): Bool {
		final path: Null<Array<String>> = NominalTypes.pathOf(subject, s.identKind, s.fieldAccessKind);
		if (path == null) return false;
		final root: String = path[0];
		return BinderScan.boundNames(operand, s.shape).contains(root)
			|| (BinderScan.resolverInvisibleBinderNames(operand, s.shape) ?? []).contains(root);
	}

}
