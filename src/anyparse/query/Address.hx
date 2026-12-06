package anyparse.query;

import anyparse.core.IdentityMap;
import anyparse.query.Matcher.Match;
import anyparse.query.Pattern.KindEquivalence;
import anyparse.query.Selector.SelectorSegment;
import anyparse.runtime.EditDistance;
import anyparse.runtime.Span;
import haxe.Exception;

using anyparse.util.Groups;
using anyparse.util.Arrays;

/**
 * The outcome of resolving one target address: the byte offset the op's
 * downstream resolver consumes, plus the resolved node when the mode yields
 * one (`--select` / `--match` always do; a position resolves the innermost
 * containing node as a best-effort extra).
 */
enum AddressResult {
	Ok(offset: Int, node: Null<QueryNode>);
	Err(message: String);
}

/**
 * One parsed set of address flags. Exactly one of the three modes must be
 * given; `nth` is a 1-based disambiguator valid with `select` / `match` only.
 */
typedef AddressSpec = {

	@:optional
	var at: String;

	@:optional
	var select: String;

	@:optional
	var match: String;

	@:optional
	var nth: Null<Int>;

	/** A bare line may resolve to a node enclosing its first character — the caller lifts by `--kind`. */
	@:optional
	var widen: Bool;

}

/**
 * A pre-order index over ONE parsed tree, shared by every address derived from
 * it. `describe` probes the tree once per candidate selector, so a report that
 * addresses every finding of a file used to re-walk that file's tree thousands
 * of times — on a large source the annotation cost several times the analysis it
 * annotates. Here those probes are lookups instead: a segment's candidates come
 * from per-kind and per-kind-and-name groups already held in document order, and
 * "does this node sit inside that one" is a comparison of pre-order intervals
 * rather than another walk.
 *
 * The index keys on node IDENTITY, so it is bound to the tree it indexed and a
 * re-parse invalidates it. Reuse therefore stays explicit at the call site
 * rather than hiding behind a cache that cannot tell a stale tree from a fresh
 * one.
 */
@:nullSafety(Strict) final class AddressIndex {

	/**
	 * Whether every spanned node sits inside its nearest spanned ancestor. That is
	 * the premise `nodeAt` prunes on, and it is a property of the tree rather than
	 * of the grammar, so it is measured while indexing instead of assumed: a tree
	 * that breaks it sends `nodeAt` back to `Engine.at`'s full walk, which makes the
	 * shortcut output-neutral on any tree rather than only on the ones checked.
	 *
	 * Readable because the two paths answer identically by design — so this flag is
	 * the ONLY observable of which one runs, and a grammar change that quietly
	 * un-nested real trees would otherwise revert the shortcut with nothing to notice.
	 */
	public var nested(default, null): Bool = true;

	/** Nodes per kind-equivalence-canonical kind, in document order — a nameless segment's candidates. */
	private final _byKind: Map<String, Array<QueryNode>> = [];

	/** Nodes per canonical kind and name — a named segment resolves without scanning its whole kind. */
	private final _byKindName: Map<String, Array<QueryNode>> = [];

	/** Pre-order rank per node; its presence is also the "does this tree hold the node" test. */
	private final _ordinalOf: IdentityMap<QueryNode, Int> = new IdentityMap();

	/** Highest pre-order rank inside a node's subtree — with `_ordinalOf` it turns descendancy into a range test. */
	private final _lastOrdinalOf: IdentityMap<QueryNode, Int> = new IdentityMap();

	/** Each node's parent — the chain `describe` widens along, without a root-down search per step. */
	private final _parentOf: IdentityMap<QueryNode, QueryNode> = new IdentityMap();

	private final _root: QueryNode;
	private final _equiv: Null<KindEquivalence>;

	public function new(root: QueryNode, ?equiv: KindEquivalence) {
		_root = root;
		_equiv = equiv;
		indexNode(root, null, null, 0);
	}

	/** The canonical, edit-stable address of `node` — `Address.describe`'s contract, answered from the index. */
	public function describe(source: String, node: QueryNode): String {
		final widened: Null<{ selector: String, unique: Bool }> = widenToUnique(node);
		if (widened == null) return positionOf(source, node);
		final selector: String = widened.selector;
		if (widened.unique) return selector;
		// Names cannot disambiguate — pick the instance ordinal.
		final matches: Array<QueryNode> = try resolveSelector(Selector.parse(selector)) catch (exception: Exception) [];
		final k: Int = matches.indexOf(node);
		return k >= 0 ? '$selector --nth ${k + 1}' : positionOf(source, node);
	}

	/**
	 * The selector that resolves to `node` and to nothing else, or null when NAMES cannot single
	 * it out — `describe` with its two non-selector answers, the instance ordinal and the
	 * `<line>:<col>` fallback, reported as an absence instead of rendered.
	 *
	 * A caller that offers its result AS A COMMAND needs that distinction, and cannot recover it
	 * from `describe`'s string: sniffing for a ` --nth ` suffix mistakes a node NAME that spells
	 * it (a string literal is a named node like any other) for the ordinal form, and nothing in
	 * the string marks the positional fallback at all — which a `>` inside a name reaches, since
	 * `Selector.parse` reads it as a child separator and the widened selector then matches
	 * nothing — the ambiguity listing then offers a bare `<line>:<col>`, which is not a selector.
	 */
	public function uniqueSelector(node: QueryNode): Null<String> {
		final widened: Null<{ selector: String, unique: Bool }> = widenToUnique(node);
		return widened != null && widened.unique ? widened.selector : null;
	}

	/**
	 * The innermost node whose span contains `offset` — `Engine.at`'s answer without
	 * `Engine.at`'s walk. A report addresses every finding of a file, so locating the
	 * node was a full pre-order per FINDING while the index it feeds is one per file;
	 * `Engine.atNested` instead descends only through the children that can hold the
	 * offset, which is the root-to-node path plus each level's siblings.
	 *
	 * All this class contributes is the PREMISE: `atNested` needs every spanned node to
	 * sit inside its nearest spanned ancestor, and `indexNode` measures exactly that
	 * while it builds. A tree that breaks it goes to `Engine.at` unchanged, so the
	 * shortcut is output-neutral on any tree rather than only on the ones checked.
	 */
	public function nodeAt(offset: Int): Null<QueryNode> {
		return nested ? Engine.atNested(_root, offset) : Engine.at(_root, offset);
	}

	/**
	 * `node`'s segment with the nearest named ancestors prepended until it resolves uniquely,
	 * and whether it got there — or null when the node does not belong to the tree indexed here. The
	 * widest selector TRIED comes back either way, because `describe`'s ordinal form is built on it.
	 *
	 * Every step prepends with `>>`, so what the walk can express is "somewhere under a named
	 * ancestor" — and DEPTH is the one thing it cannot say. That is invisible almost everywhere,
	 * because a node at a different depth almost always has a named ancestor the other lacks. The
	 * exception is the ROOT: it is the one ancestor every node shares and the one that is always
	 * nameless, so a node hanging directly off it has no named ancestor at all and its bare
	 * segment matches every same-kind node in the file. `--select 'Conditional'` on a file with a
	 * module-level region and a member-level one was exactly that — ambiguous, with `--nth` the
	 * only offer, while `module > Conditional` picks the first and no listing spelled it.
	 *
	 * So the last attempt anchors at the root with a DIRECT-CHILD combinator. Only for a direct
	 * child of the root: deeper, the ordinal is genuinely what separates the candidates, and
	 * prepending a root segment there would neither disambiguate nor be worth the walk (a
	 * non-descendant segment sends `resolveSelector` to the full `Engine.select`). A failed
	 * attempt costs the caller nothing — the accumulated `>>` selector is what comes back, so
	 * `describe`'s ordinal form is unchanged for every node this cannot single out.
	 */
	private function widenToUnique(node: QueryNode): Null<{ selector: String, unique: Bool }> {
		if (!_ordinalOf.exists(node)) return null;
		var selector: String = segmentOf(node);
		if (uniquelyResolves(selector, node)) return { selector: selector, unique: true };
		var ancestor: Null<QueryNode> = _parentOf[node];
		while (ancestor != null) {
			final above: QueryNode = ancestor;
			if (above.name != null) {
				selector = '${segmentOf(above)} >> $selector';
				if (uniquelyResolves(selector, node)) return { selector: selector, unique: true };
			}
			ancestor = _parentOf[above];
		}
		if (_parentOf[node] == _root) {
			final anchored: String = '${segmentOf(_root)} > $selector';
			if (uniquelyResolves(anchored, node)) return { selector: anchored, unique: true };
		}
		return { selector: selector, unique: false };
	}

	/**
	 * Whether `selectorExpr` resolves to exactly `node` — `Engine.select`'s answer, read
	 * off the index. The question is "exactly one", so a second match already settles it:
	 * the resolve stops there instead of collecting every sibling of a selector whose whole
	 * purpose is to be rejected and widened.
	 */
	private function uniquelyResolves(selectorExpr: String, node: QueryNode): Bool {
		final matches: Array<QueryNode> = try resolveSelector(Selector.parse(selectorExpr), 2) catch (exception: Exception) return false;
		return matches.length == 1 && matches[0] == node;
	}

	/**
	 * `Engine.select` for the all-descendant selectors `describe` builds: every
	 * segment after the first matches at any depth below the previous one, so the
	 * candidate set narrows step by step from the outermost segment. A direct-child
	 * (`>`) segment can only appear when a node NAME contains a `>` — a shape this
	 * narrowing does not model, so it defers to `selectByWalk`.
	 *
	 * The result is READ-ONLY: a single-segment selector hands back the index's own
	 * group rather than a copy.
	 *
	 * `limit` (0 = every match) caps the LAST segment only: an earlier segment's matches
	 * are the next one's search scope, so truncating one there would drop matches rather
	 * than defer them. It is a cap on the answer, not a change to it — a caller reading
	 * `length` past the cap must not pass one. Best-effort, too: a single-segment selector
	 * answers unbounded (its group is the index's own array, which must not be sliced) and
	 * so does `selectByWalk`. The only caller asks whether the answer is exactly one, and
	 * that question survives an over-long answer.
	 */
	private function resolveSelector(selector: Selector, limit: Int = 0): Array<QueryNode> {
		final segments: Array<SelectorSegment> = selector.segments;
		for (i in 1...segments.length) if (!segments[i].descendant) return selectByWalk(selector, segments);
		var current: Array<QueryNode> = candidatesFor(segments[0]);
		for (i in 1...segments.length) {
			if (current.length == 0) return current;
			current = descendantsOf(current, candidatesFor(segments[i]), i == segments.length - 1 ? limit : 0);
		}
		return current;
	}

	/**
	 * `Engine.select` for a selector the interval narrowing cannot model. Reached only when a
	 * node NAME holds a `>`, which `Selector.parse` reads as a direct-child separator — not a
	 * corner case: a string literal containing `>` is a node like any other, and this repo's
	 * own sources hold thousands. The walk costs exactly what the index exists to avoid, so ask
	 * the index first: `candidatesFor` IS a segment's match set, so a segment with an empty
	 * group matches nothing and the whole selector resolves to nothing however it is walked.
	 * Output-neutral by construction — it changes only how long the answer takes.
	 */
	private function selectByWalk(selector: Selector, segments: Array<SelectorSegment>): Array<QueryNode> {
		for (segment in segments) if (candidatesFor(segment).length == 0) return [];
		return Engine.select(_root, selector, _equiv);
	}

	/** Every node `segment` matches, in document order — the index's own group, never copied. */
	private function candidatesFor(segment: SelectorSegment): Array<QueryNode> {
		final equiv: Null<KindEquivalence> = _equiv;
		final kind: String = equiv == null ? segment.kind : equiv.canon(segment.kind);
		final name: Null<String> = segment.name;
		return name == null ? _byKind[kind] ?? [] : _byKindName[groupKey(kind, name)] ?? [];
	}

	/**
	 * The members of `group` sitting strictly inside one of `outers`, in document
	 * order and without repeats. Both lists are document-ordered and subtrees are
	 * nested or disjoint, so the outers' pre-order intervals sweep `group` left to
	 * right: each starts at a binary search and stops at the first node past its end.
	 *
	 * `limit` (0 = every match) stops the sweep once that many are found. The prefix is
	 * the same one the unbounded sweep produces, so a bounded call answers "are there at
	 * least N" without paying for the rest.
	 */
	private function descendantsOf(outers: Array<QueryNode>, group: Array<QueryNode>, limit: Int = 0): Array<QueryNode> {
		final found: Array<QueryNode> = [];
		var emitted: Int = -1;
		for (outer in outers) {
			final first: Null<Int> = _ordinalOf[outer];
			final last: Null<Int> = _lastOrdinalOf[outer];
			if (first == null || last == null) throw new Exception('address index: outer ${outer.kind} is not indexed (unreachable)');
			var i: Int = lowerBound(group, first + 1);
			if (i <= emitted) i = emitted + 1;
			while (i < group.length) {
				final ordinal: Null<Int> = _ordinalOf[group[i]];
				if (ordinal == null) throw new Exception('address index: candidate ${group[i].kind} is not indexed (unreachable)');
				if (ordinal > last) break;
				found.push(group[i]);
				if (limit > 0 && found.length >= limit) return found;
				emitted = i;
				i++;
			}
		}
		return found;
	}

	/** The first index in the document-ordered `group` whose pre-order rank reaches `ordinal`. */
	private function lowerBound(group: Array<QueryNode>, ordinal: Int): Int {
		var lo: Int = 0;
		var hi: Int = group.length;
		while (lo < hi) {
			final mid: Int = (lo + hi) >> 1;
			final rank: Null<Int> = _ordinalOf[group[mid]];
			if (rank == null) throw new Exception('address index: candidate ${group[mid].kind} is not indexed (unreachable)');
			if (rank < ordinal)
				lo = mid + 1;
			else
				hi = mid;
		}
		return lo;
	}

	/**
	 * Record `node` and its subtree, returning the next free pre-order rank. An
	 * already-recorded node is skipped whole, so a tree reaching the same node twice
	 * keeps the FIRST occurrence throughout — its parent, and also its interval, so a
	 * selector rooted at the SECOND parent would not see it as a descendant.
	 * Real trees are trees: no node identity is shared in practice.
	 * Runs after `_equiv` is assigned, and must: it buckets by the CANONICAL kind, so
	 * an earlier call would group by the raw kind with no error and no failing test.
	 * `enclosing` is the nearest SPANNED ancestor's span rather than the parent's, so a
	 * spanless node in between does not hide a grandchild that escapes its grandparent
	 * — the containment `nodeAt` prunes on is exactly the one measured here. That test
	 * runs BEFORE the skip, because the skip keeps only the first parent: a node reached
	 * a second time would otherwise never have its second enclosure checked, and a DAG
	 * would pass for nested while `nodeAt`'s pruning could no longer reach it.
	 */
	private function indexNode(node: QueryNode, parent: Null<QueryNode>, enclosing: Null<Span>, ordinal: Int): Int {
		final span: Null<Span> = node.span;
		if (span != null && enclosing != null && (span.from < enclosing.from || span.to > enclosing.to)) nested = false;
		if (_ordinalOf.exists(node)) return ordinal;
		_ordinalOf[node] = ordinal;
		if (parent != null) _parentOf[node] = parent;
		final equiv: Null<KindEquivalence> = _equiv;
		final kind: String = equiv == null ? node.kind : equiv.canon(node.kind);
		bucket(_byKind, kind).push(node);
		final name: Null<String> = node.name;
		if (name != null) bucket(_byKindName, groupKey(kind, name)).push(node);
		final within: Null<Span> = span ?? enclosing;
		var next: Int = ordinal + 1;
		for (child in node.children) next = indexNode(child, node, within, next);
		_lastOrdinalOf[node] = next - 1;
		return next;
	}

	/** Kind and name joined into one map key, the same way a selector segment spells the pair. */
	private static inline function groupKey(kind: String, name: String): String {
		return '$kind:$name';
	}

	/** The group for `key`, created on first use. */
	private static function bucket(buckets: Map<String, Array<QueryNode>>, key: String): Array<QueryNode> {
		final existing: Null<Array<QueryNode>> = buckets[key];
		if (existing != null) return existing;
		final fresh: Array<QueryNode> = [];
		buckets[key] = fresh;
		return fresh;
	}

	/** One selector segment for a node: `Kind` or `Kind:name`. */
	private static function segmentOf(node: QueryNode): String {
		final name: Null<String> = node.name;
		return name != null ? '${node.kind}:$name' : node.kind;
	}

	/**
	 * The `<line>:<col>` fallback address. Kept off the main path on purpose:
	 * `Span.lineCol` counts newlines from byte zero, so deriving it eagerly cost
	 * one full source scan per address for a string almost every call discards.
	 */
	private static function positionOf(source: String, node: QueryNode): String {
		final span: Null<Span> = node.span;
		if (span == null) return '?:?';
		final pos: Position = span.lineCol(source);
		return '${pos.line}:${pos.col}';
	}

}

/**
 * One `AddressIndex` held across consecutive addresses of the SAME tree — the shape the JSON lint
 * report needs, where findings arrive grouped by file and each one asks for the address of a node
 * in that file's tree.
 *
 * The memo is an INSTANCE field and the instance belongs to the run that made it: nothing here is
 * process-scoped, and an addresser dropped at the end of a report retains no tree. The slot is
 * keyed by the tree OBJECT rather than by a path, because the parse cache is keyed by CONTENT and
 * an index handed a node it never indexed degrades every address to `<line>:<col>` in silence.
 *
 * ONE slot is enough because a caller walks a file's findings together; a tree seen again after
 * another one in between simply rebuilds. `indexBuilds` counts the builds, and it is the ONLY
 * observable of whether the memo is live — the addresses are identical either way, so a
 * rebuild-per-address regression is invisible to every other gate. It has been dead once already:
 * the two captured locals this class replaces were `var`s the report's own closure wrote, an
 * autofix pass read those writes as dead stores, deleted them and turned the locals `final`, and
 * every finding paid a whole-tree index from then on, which cost the JSON
 * report orders of magnitude more than the text one over the same findings.
 */
@:nullSafety(Strict) final class TreeAddresser {

	/** How many indexes this addresser has built — one per run of consecutive addresses in one tree. */
	public var indexBuilds(default, null): Int = 0;

	private final _equiv: Null<KindEquivalence>;

	private var _tree: Null<QueryNode> = null;
	private var _index: Null<AddressIndex> = null;

	public function new(?equiv: KindEquivalence) {
		_equiv = equiv;
	}

	/**
	 * The canonical, edit-stable address of the innermost node of `tree` containing `offset`, or
	 * null when the tree holds no such node.
	 */
	public function addressAt(tree: QueryNode, source: String, offset: Int): Null<String> {
		var index: Null<AddressIndex> = _index;
		if (index == null || _tree != tree) {
			index = Address.describerFor(tree, _equiv);
			_tree = tree;
			_index = index;
			indexBuilds++;
		}
		final node: Null<QueryNode> = index.nodeAt(offset);
		return node == null ? null : index.describe(source, node);
	}

}

/**
 * The shared target-address resolver of the mutation ops — one place that
 * turns any accepted address form into a byte offset (and node):
 *
 *  - **`<line>[:<col>]`** — a 1-based position. Column omitted → the first
 *    non-whitespace character of the line (line numbers come from lint /
 *    compiler output; the column is the fiddly part, so it is optional).
 *  - **`--select '<sel>'`** — a Selector v2 path (`Kind[:name]`, `>` direct
 *    child, `>>` any-depth descendant), kind-equivalence-aware.
 *  - **`--match '<pattern>'`** — an `apq search` structural pattern
 *    (`$x` metavars); the matched node is the target.
 *
 * `--select` / `--match` must resolve to exactly ONE node; several matches
 * need `--nth <k>` (1-based, document order) — the ambiguity error lists the
 * first candidates with their positions so the pick is one step away.
 * Addresses are edit-stable (a name / pattern survives edits above it), so
 * chains of ops need no re-locate step — prefer them over positions.
 */
@:nullSafety(Strict) final class Address {

	/** How many candidates an ambiguity error lists before eliding the rest. */
	private static inline final CANDIDATE_LIMIT: Int = 5;

	/** How many other-kind carriers of a name a `matched no nodes` refusal names before eliding the rest. */
	private static inline final KIND_HINT_LIMIT: Int = 3;

	private function new() {}

	/**
	 * Resolve `spec` against a parsed tree. Exactly one mode must be present;
	 * every failure is a user-facing `Err` the op prefixes with its own name.
	 */
	public static function resolve(tree: QueryNode, source: String, plugin: GrammarPlugin, spec: AddressSpec): AddressResult {
		final modes: Int = (spec.at != null ? 1 : 0) + (spec.select != null ? 1 : 0) + (spec.match != null ? 1 : 0);
		if (modes == 0) return Err("no target address — give <line>[:<col>], --select '<sel>', or --match '<pattern>'");
		if (modes > 1) return Err('give exactly one of <line>[:<col>] / --select / --match');
		if (spec.nth != null && spec.at != null) return Err('--nth applies to --select / --match only');
		final at: Null<String> = spec.at;
		if (at != null) return resolveAt(tree, source, plugin, at, spec.widen == true);
		final sel: Null<String> = spec.select;
		if (sel != null) return resolveSelect(tree, source, plugin, sel, spec.nth);
		final pattern: Null<String> = spec.match;
		return pattern != null ? resolveMatch(tree, source, plugin, pattern, spec.nth) : Err('no address mode');
	}

	/**
	 * The innermost ancestor-or-self of `node` matching `kind` (kind-equivalence
	 * aware) — the `--kind` LIFT for `--select` / `--match` addresses: a pattern
	 * matches the expression node (`addCase(x)` = the Call), while the edit often
	 * wants its statement (`--kind ExprStmt`). Null when no ancestor matches.
	 */
	public static function liftToKind(tree: QueryNode, node: QueryNode, kind: String, equiv: Null<KindEquivalence>): Null<QueryNode> {
		final path: Null<Array<QueryNode>> = TreePath.pathTo(tree, node);
		if (path == null) return null;
		final seg: SelectorSegment = new SelectorSegment(kind, null);
		var i: Int = path.length - 1;
		while (i >= 0) {
			if (seg.matches(path[i], equiv)) return path[i];
			i--;
		}
		return null;
	}

	/**
	 * Byte offset of the node's NAME token within its span — the first
	 * word-boundary occurrence of `node.name` at-or-after `span.from` (a decl's
	 * name follows its keyword: `function NAME`, `var NAME`, `class NAME`). The
	 * cursor-based fn-ops resolve an identifier AT the cursor, so a named address
	 * must land on the name, not the leading keyword. Null for an unnamed node or
	 * a name its span does not contain.
	 */
	public static function nameTokenOffset(source: String, node: QueryNode): Null<Int> {
		final name: Null<String> = node.name;
		final span: Null<Span> = node.span;
		if (name == null || span == null || name.length == 0) return null;
		final at: Int = SourceText.identTokenOffset(source, span, name);
		return at < 0 ? null : at;
	}

	/**
	 * The canonical, edit-stable address of `node` — the SHORTEST selector that
	 * resolves to exactly it: the node's own `Kind[:name]` segment, prefixed with
	 * named ancestors (`>>`) one at a time until unique, and disambiguated with
	 * `--nth <k>` when names alone cannot tell instances apart. The follow-up op
	 * in a chain can use it verbatim instead of a position that the first edit
	 * may have shifted. Falls back to `<line>:<col>` for an unreachable node.
	 */
	public static function describe(tree: QueryNode, source: String, node: QueryNode, ?equiv: KindEquivalence): String {
		return describerFor(tree, equiv).describe(source, node);
	}

	/**
	 * An `AddressIndex` over `tree` — the reusable form of `describe` for a caller
	 * that addresses MANY nodes of the SAME tree (the JSON lint report asks for one
	 * address per finding). `describe` builds a throwaway index per call, so a single
	 * address pays for a whole-tree walk it cannot amortise; every address after the
	 * first is what the index is for.
	 * The index is bound to `tree`, so reuse stays explicit at the call site: a caller
	 * that re-parses must take a new one.
	 */
	public static function describerFor(tree: QueryNode, ?equiv: KindEquivalence): AddressIndex {
		return new AddressIndex(tree, equiv);
	}

	/**
	 * The kinds `selector` names that this grammar's parser projects no node for — a `--select`
	 * typed against the wrong vocabulary, which today is indistinguishable from a correct
	 * selector that simply matches nothing HERE.
	 *
	 * The tree's own root kind is admitted alongside the grammar's vocabulary: the plugin mints
	 * it in `parseFile` rather than projecting it, and every top-level `AddressIndex.describe`
	 * anchor spells it.
	 */
	public static function unknownSelectorKinds(tree: QueryNode, plugin: GrammarPlugin, selector: Selector): Array<String> {
		return unknownKinds(plugin, selector.segments.map(segment -> segment.kind), [tree.kind]);
	}

	/**
	 * Which of `kinds` this grammar's parser projects no node for — the one vocabulary check
	 * behind every kind name a user is allowed to type, a `--select` segment and a walker's
	 * `--kind` alike.
	 *
	 * Read off `GrammarPlugin.projectedKinds`, never a literal list: the check has to hold for
	 * every grammar the engine can load, and a kind name spelled in this package would be a
	 * grammar leaking into the generic layer. Two spellings are admitted beyond that vocabulary —
	 * the kind-equivalence canon of a name (`--select ClassDecl` reaching a `ClassForm`), and
	 * whatever the CALLER mints itself, which arrives in `alsoKnown`: a walker's synthetic kinds
	 * (`apq lit` mints `Comment` and `Directive`), a tree's root kind. Those belong to the code
	 * that mints them, which is why they are an argument here instead of a list. A grammar
	 * publishing NO vocabulary answers empty: no diagnosis is better than calling every kind
	 * unknown.
	 */
	public static function unknownKinds(plugin: GrammarPlugin, kinds: Array<String>, alsoKnown: Array<String>): Array<String> {
		final projected: Array<String> = plugin.projectedKinds();
		if (projected.length == 0) return [];
		final equiv: Null<KindEquivalence> = plugin.selectKindEquivalence();
		final out: Array<String> = [];
		for (kind in kinds) {
			if (alsoKnown.contains(kind) || projected.contains(kind)) continue;
			if (equiv != null && projected.contains(equiv.canon(kind))) continue;
			out.pushUnique(kind);
		}
		return out;
	}

	/**
	 * The unknown-kind clauses for `kinds`, joined with `; ` — empty when every one of them is a
	 * kind this grammar projects. The walkers' `--kind` gate and the edit ops' `--kind` lift both
	 * answer with this, so a misspelling reads the same wherever it was typed.
	 */
	public static function unknownKindClauses(plugin: GrammarPlugin, kinds: Array<String>, alsoKnown: Array<String>): String {
		final vocabulary: Array<String> = plugin.projectedKinds().concat(alsoKnown);
		return unknownKinds(plugin, kinds, alsoKnown).map(kindNotProjected.bind(_, vocabulary)).join('; ');
	}

	/**
	 * The whole explanatory tail of a `--select` that matched nothing: the kinds no rule of this
	 * grammar projects (each with the nearest spellings that ARE projected), then the
	 * declarations carrying the name under some OTHER kind.
	 *
	 * Either half can be empty, and the unknown-kind half comes FIRST because it is the root
	 * cause whenever it fires: after `FnMembr:x`, a name hint pointing at `FnMember:x` reads as
	 * "that name lives elsewhere", when what happened is that the kind does not exist at all.
	 */
	public static function selectMissHint(tree: QueryNode, source: String, plugin: GrammarPlugin, selector: Selector): String {
		final vocabulary: Array<String> = plugin.projectedKinds().concat([tree.kind]);
		final unknown: Array<String> = unknownSelectorKinds(tree, plugin, selector);
		final clauses: Array<String> = unknown.map(kindNotProjected.bind(_, vocabulary));
		// Only an unprojected kind after a name is evidence the name was split at a `>`; a named path over real kinds just missed.
		var named: Bool = false;
		for (segment in selector.segments) {
			if (named && unknown.contains(segment.kind)) {
				clauses.push(Selector.QUOTED_NAME_HINT);
				break;
			}
			if (segment.name != null) named = true;
		}
		final names: String = kindHint(tree, source, plugin, selector);
		if (names.length > 0) clauses.push(names);
		return clauses.length == 0 ? '' : ' — ${clauses.join('; ')}';
	}

	/**
	 * A position inside its line's leading whitespace moves to the line's first token, the snap a bare
	 * `<line>` makes; any other position stays where it is.
	 */
	public static function snapIndent(source: String, offset: Int): Int {
		return SourceText.startsItsLine(source, offset) ? SourceText.spaceEndFrom(source, offset) : offset;
	}

	/**
	 * One kind's clause: that no rule of this grammar projects it, plus the nearest spellings of
	 * `vocabulary` it could have been. `vocabulary` carries the caller's own minted kinds too —
	 * a `--kind Coment` whose fix is `Comment` has to be able to reach it.
	 */
	private static function kindNotProjected(kind: String, vocabulary: Array<String>): String {
		// The pool here is the WHOLE grammar vocabulary, not the handful of kinds a file happens
		// to hold, and `closest`'s flat Levenshtein ceiling turns every short query into noise —
		// `Fix` comes back `Div, Add, And` and `*` comes back `Eq, Gt, In`. Keep a substring lead
		// (`Expr` -> `FnExpr` is real) and otherwise demand a distance under half the query, which is
		// what lets `ClassDeclz` -> `ClassDecl` through and stops `Fix`.
		final near: Array<String> = kind.length == 0
			? []
			: EditDistance.closest(kind, vocabulary)
				.filter(candidate -> candidate.indexOf(kind) >= 0 || EditDistance.between(kind, candidate, kind.length) * 2 < kind.length);
		return near.length == 0
			? '"$kind" is not a node kind this grammar projects'
			: '"$kind" is not a node kind this grammar projects (did you mean ${near.join(', ')}?)';
	}

	/** A position `<line>[:<col>]`; a missing column snaps to the line's first non-whitespace character. */
	private static function resolveAt(tree: QueryNode, source: String, plugin: GrammarPlugin, at: String, widen: Bool): AddressResult {
		final colon: Int = at.indexOf(':');
		final lineText: String = colon >= 0 ? at.substring(0, colon) : at;
		final line: Null<Int> = Std.parseInt(lineText);
		if (line == null || line < 1 || '$line' != lineText.trim())
			return Err('malformed position "$at" — expected <line>[:<col>] (1-based)');
		if (colon >= 0) {
			final colText: String = at.substring(colon + 1);
			final col: Null<Int> = Std.parseInt(colText);
			if (col == null || col < 1 || '$col' != colText.trim())
				return Err('malformed position "$at" — expected <line>[:<col>] (1-based)');
			final offset: Int = Span.offsetOf(source, line, col);
			return Ok(offset, Engine.at(tree, offset));
		}
		final offset: Int = SourceText.spaceEndFrom(source, Span.offsetOf(source, line, 1));
		if (offset >= source.length) return Err('line $line is past the end of the file');
		if (source.fastCodeAt(offset) == '\n'.code) return Err('line $line is blank — no element starts on it');
		final target: Int = declAfterModifierPrefix(tree, source, offset);
		final node: Null<QueryNode> = Engine.at(tree, target);
		final from: Null<Int> = node?.span?.from;
		return widen || node == null || from == null || from == target
			? Ok(target, node)
			: Err(noNodeStarts(tree, source, plugin, line, node));
	}

	/**
	 * The refusal of a bare line on which no node starts: `Engine.at` would answer the node that merely
	 * SPANS the line's first character (a closing `}` or `]`, a continuation line), and a write op
	 * would then replace that whole container. Lists the enclosing nodes, innermost first, with a
	 * selector each.
	 */
	private static function noNodeStarts(tree: QueryNode, source: String, plugin: GrammarPlugin, line: Int, innermost: QueryNode): String {
		final index: AddressIndex = describerFor(tree, plugin.selectKindEquivalence());
		final enclosing: Array<QueryNode> = (TreePath.pathTo(tree, innermost) ?? [innermost]).filter(n -> n.span != null);
		enclosing.reverse();
		final shown: Int = enclosing.length < CANDIDATE_LIMIT ? enclosing.length : CANDIDATE_LIMIT;
		final lines: Array<String> = [ for (i in 0...shown) '  ${candidateLabel(index, source, enclosing[i])}' ];
		final more: String = enclosing.length > shown ? '\n  … ${enclosing.length - shown} more' : '';
		return 'no node starts on line $line — address one of the nodes enclosing it (innermost first) with --select, '
			+ 'or give <line>:<col> of the node to take:\n'
			+ lines.join('\n')
			+ more;
	}

	/**
	 * The offset a BARE line number addresses, given the offset of the line's first non-whitespace
	 * character. A declaration's modifiers and metadata project as SIBLINGS before it, so that
	 * character is `public` / `static` / `@:meta` and `Engine.at` lands on the prefix, not on the
	 * declaration the line declares — every op then refuses a position copied straight out of lint or
	 * compiler output. Walk the prefix run onto the declaration, the same grouping `declGroupSpan`
	 * applies to structural edits. `<line>:<col>` keeps resolving exactly, so the prefix nodes stay
	 * addressable.
	 */
	private static function declAfterModifierPrefix(tree: QueryNode, source: String, offset: Int): Int {
		var at: Int = offset;
		var node: Null<QueryNode> = Engine.at(tree, at);
		while (node != null && MemberKinds.isModifierOrMetaKind(node.kind)) {
			final span: Null<Span> = node.span;
			if (span == null) break;
			var next: Int = span.to;
			while (next < source.length && SourceText.isSpace(source.fastCodeAt(next))) next++;
			if (next >= source.length || next <= at) break;
			final ahead: Null<QueryNode> = Engine.at(tree, next);
			// Only a node that STARTS here is the thing the line declares. Anything else means the walk
			// ran into trivia (a comment between the prefix and the declaration) and `Engine.at` answered
			// with the enclosing type — keep the prefix node rather than widen the address to a container.
			final aheadSpan: Null<Span> = ahead?.span;
			if (aheadSpan == null || aheadSpan.from != next) break;
			at = next;
			node = ahead;
		}
		return at;
	}

	/** A Selector v2 path — must resolve to exactly one node (or `nth` picks among several). */
	private static function resolveSelect(
		tree: QueryNode, source: String, plugin: GrammarPlugin, selectorExpr: String, nth: Null<Int>
	): AddressResult {
		final selector: Selector = try {
			Selector.parse(selectorExpr);
		} catch (exception: Exception) {
			return Err('malformed selector "$selectorExpr": ${exception.message}');
		};
		final equiv: Null<KindEquivalence> = plugin.selectKindEquivalence();
		final matches: Array<QueryNode> = Engine.select(tree, selector, equiv);
		return matches.length == 0
			? Err('--select "$selectorExpr" matched no nodes${selectMissHint(tree, source, plugin, selector)}')
			: pick(tree, source, equiv, matches, '--select "$selectorExpr"', nth);
	}

	/** An `apq search` pattern — the matched node is the target; same exactly-one / `nth` discipline. */
	private static function resolveMatch(
		tree: QueryNode, source: String, plugin: GrammarPlugin, patternSource: String, nth: Null<Int>
	): AddressResult {
		final pattern: Pattern = try {
			plugin.parsePattern(patternSource);
		} catch (exception: Exception) {
			return Err('malformed pattern "$patternSource": ${exception.message}');
		};
		final found: Array<Match> = Matcher.search(pattern, tree);
		final nodes: Array<QueryNode> = [];
		for (m in found) {
			final node: Null<QueryNode> = nodeAtSpan(tree, m.span);
			if (node != null && !nodes.contains(node)) nodes.push(node);
		}
		return pick(tree, source, plugin.selectKindEquivalence(), nodes, '--match "$patternSource"', nth);
	}

	/**
	 * One clause of a `matched no nodes` refusal: the selector's NAME does exist, under other
	 * kinds — the selector to use instead, with the position it is at. `selectMissHint` composes
	 * it with the unknown-kind clause and owns the separator, so this returns a BARE clause.
	 *
	 * A kind mismatch answered with nothing but "matched no nodes", which reads as "there is no such
	 * declaration" and sends the caller looking for a typo. The sharpest case is a MODULE-LEVEL
	 * function: every in-type habit spells `FnMember:<name>`, the grammar calls it `FnDecl`, and the
	 * op said only that the name matched nothing.
	 */
	private static function kindHint(tree: QueryNode, source: String, plugin: GrammarPlugin, selector: Selector): String {
		// A selector with an ANCESTOR chain constrains where the node may sit, and a hint read off a
		// bare name cannot honour that: answering `ClassDecl:Foo >> FnMember:bar` with
		// `try --select "FnMember:bar"` points at some OTHER class's `bar`, and an op run on the
		// suggestion edits it. Say nothing rather than name the wrong declaration.
		if (selector.segments.length != 1) return '';
		final name: Null<String> = selector.segments[0].name;
		if (name == null) return '';
		// DECLARATION hosts only. `QueryNode.name` is set on named REFERENCES too, so a bare name walk
		// answers with the call site (`IdentExpr:bar`) ahead of the method it calls, in document
		// order — and that is what the suggestion would then have addressed.
		final found: Array<QueryNode> = [];
		collectNamed(tree, name, plugin.metaShape().declHostKinds, found);
		if (found.length == 0) return '';
		final shown: Int = found.length < KIND_HINT_LIMIT ? found.length : KIND_HINT_LIMIT;
		final kinds: Array<String> = [ for (i in 0...shown) describeNode(source, found[i]) ];
		final more: String = found.length > shown ? ', …' : '';
		return '"$name" exists as ${kinds.join(', ')}$more; try --select "${found[0].kind}:$name"';
	}

	/** Every DECLARATION node in `tree` carrying `name`, in document order. */
	private static function collectNamed(node: QueryNode, name: String, hosts: Array<String>, out: Array<QueryNode>): Void {
		if (node.name == name && hosts.contains(node.kind)) out.push(node);
		for (c in node.children) collectNamed(c, name, hosts, out);
	}

	/** Apply the exactly-one / `nth` discipline to a candidate list; the ambiguity error lists positions ready for an `--nth` pick. */
	private static function pick(
		tree: QueryNode, source: String, equiv: Null<KindEquivalence>, nodes: Array<QueryNode>, what: String, nth: Null<Int>
	): AddressResult {
		if (nodes.length == 0) return Err('$what matched no nodes');
		if (nth != null)
			return nth < 1 || nth > nodes.length
				? Err('--nth $nth out of range — $what matched ${nodes.length} node(s)')
				: toResult(nodes[nth - 1], what);
		if (nodes.length <= 1) return toResult(nodes[0], what);
		final shown: Int = nodes.length < CANDIDATE_LIMIT ? nodes.length : CANDIDATE_LIMIT;
		// The index is built HERE and not by the caller: an ambiguity is the rare path, and every
		// resolve would otherwise pay for a whole-tree index that the single-match answer discards.
		final index: AddressIndex = describerFor(tree, equiv);
		final lines: Array<String> = [
			for (i in 0...shown) '  #${i + 1} ${candidateLabel(index, source, nodes[i])}${insideMark(nodes, i)}'
		];
		final more: String = nodes.length > shown ? '\n  … ${nodes.length - shown} more' : '';
		return Err('$what matched ${nodes.length} nodes — narrow it or pick one with --nth <k>:\n' + lines.join('\n') + more);
	}

	/**
	 * The listing suffix for row `i` when its span lies inside an earlier row's: `--nth` counts every
	 * match in document order, nested ones included, so the ordinal of a nested row is not its
	 * top-level rank. Names the NEAREST enclosing row; a row nothing encloses gets no suffix.
	 */
	private static function insideMark(nodes: Array<QueryNode>, i: Int): String {
		final own: Null<Span> = nodes[i].span;
		if (own == null) return '';
		var j: Int = i - 1;
		while (j >= 0) {
			final outer: Null<Span> = nodes[j].span;
			if (outer != null && outer.from <= own.from && own.to <= outer.to) return '  (inside #${j + 1})';
			j--;
		}
		return '';
	}

	/**
	 * One candidate's line in an ambiguity refusal: its position and kind, plus the SELECTOR that addresses
	 * that candidate alone when names can spell one. `AddressIndex.describe` already answers that — it is
	 * the address a position-addressed op echoes back as `target …`, and the one the `source` read-guard
	 * menu lists — so a listing that stops at `<line>:<col> Kind` withholds an address the resolver
	 * computes for every other caller: `--select 'Conditional'` over a file with a module-level region and
	 * a member-level one can offer only `--nth`, while the index spells the second `ClassForm:C >>
	 * Conditional`.
	 *
	 * A candidate only an ORDINAL separates keeps the bare line: `describe` answers `<sel> --nth k`
	 * there, which is exactly what the message already offers, and repeating it per candidate would
	 * be noise rather than a second way in.
	 */
	private static function candidateLabel(index: AddressIndex, source: String, node: QueryNode): String {
		final base: String = describeNode(source, node);
		final selector: Null<String> = index.uniqueSelector(node);
		return selector == null ? base : '$base  --select \'$selector\'';
	}

	/** The chosen node as a result — its span start is the offset the ops consume. */
	private static function toResult(node: QueryNode, what: String): AddressResult {
		final span: Null<Span> = node.span;
		return span == null ? Err('$what resolved a node with no source span') : Ok(span.from, node);
	}

	/** One candidate line for the ambiguity listing: position + kind (+ name). */
	private static function describeNode(source: String, node: QueryNode): String {
		final span: Null<Span> = node.span;
		if (span == null) return '(no span) ${node.kind}';
		final pos: Position = span.lineCol(source);
		final name: Null<String> = node.name;
		return '${pos.line}:${pos.col} ${node.kind}${name != null ? ':$name' : ''}';
	}

	/** The first pre-order node whose span equals `span` exactly — a `Match.span` is always some input node's span. */
	private static function nodeAtSpan(tree: QueryNode, span: Span): Null<QueryNode> {
		final own: Null<Span> = tree.span;
		return own != null && own.from == span.from && own.to == span.to ? tree : tree.children.findMap(c -> nodeAtSpan(c, span));
	}

}
