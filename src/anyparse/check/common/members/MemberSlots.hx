package anyparse.check.common.members;

import anyparse.check.scan.EnumAbstractForms;
import anyparse.query.CondDirectives;
import anyparse.query.ElementSpan;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.query.SourceComments;
import anyparse.query.SourceText;

using anyparse.util.Strings;

/**
 * One type-member paired with its canonical-order rank and its full source slot (leading doc +
 * modifier/`@:meta` run + decl), for the order check and the reordering autofix. `metaNames` names
 * the annotations of the slot; having one is what pins a member's relative position inside a type
 * whose build macro reads the field list in declaration order (`macroBuiltMetaOrderKept`); `metaOwnLine` that the
 * annotation run ends its line, what the writer's metadata-as-doc blank-line rule reads.
 *
 * Slots are DISJOINT and each ends at the member's own last code byte: the parser stretches some
 * expression-body spans over the trailing trivia, and `ownSourceEnd` cuts that back off
 * - an overlap would make the reorder duplicate or strand a neighbour's doc comment.
 * `leadComments` are the comments the slot opens with, before the declaration itself, in source
 * order - the writer's leading comments of the member, which its doc-comment blank-line rule reads.
 */
typedef OrderedMember = {

	var node: QueryNode;
	var rank: MemberRank;
	var index: Int;
	var span: Span;
	var isField: Bool;
	var isStatic: Bool;
	var isInline: Bool;

	/** The names of the annotations in the member's leading run, as the source spells them: the `name` of each annotation node. */
	var metaNames: Array<String>;

	/** Whether the member keeps its source order among the members marked so (`FixedOrderMeta.mark`). */
	var fixedOrder: Bool;

	var metaOwnLine: Bool;
	var initNode: Null<QueryNode>;
	var condition: Null<String>;
	var branch: Null<BranchInfo>;
	var regionFrom: Int;
	var regionTo: Int;
	var leadTrivia: String;
	var leadFrom: Int;
	var leadComments: Array<String>;

	/** Whether a branch directive (`#elseif` / `#else`) stands between the previous collected member and this one. */
	var branchBefore: Bool;

	/** Where the first line of an opener directive (`#if`) between the previous collected member and this one starts, or -1. */
	var gapOpenFrom: Int;

	/** Where the last line holding only a closer directive (`#end`) between the previous collected member and this one ends, or -1. */
	var gapCloseTo: Int;

	/**
	 * Whether the member belongs to the documented subgroup: an unconditional field headed by a doc-block comment that
	 * describes it alone (`MemberDocs.mark`). A source fact, independent of any option.
	 */
	var documented: Bool;

	/** Whether the member is headed by a doc-block comment that also names the next same-kind field, so it stays in its run. */
	var docShared: Bool;

}

/**
 * What `MemberSlots` reads of a file, resolved once for all its containers: the text, the grammar's kinds and the facts scanned
 * off the text before the walk (`accessors` as `TypeInfoProvider.propertyAccessors`, `valueStarts` as
 * `EnumAbstractForms.valueStarts` answer them).
 */
typedef SlotScan = {
	final source: String;
	final shape: RefShape;
	final metas: MetaShape;
	final comments: Array<{ from: Int, to: Int, isLine: Bool }>;
	final directives: Array<CondDirective>;
	final accessors: Map<Int, Bool>;
	final valueStarts: Array<Int>;
}

/** What the modifiers and annotations above a member say of it (`OrderedMember` carries the same names). */
private typedef MemberHead = {
	final isStatic: Bool;
	final isPublic: Bool;
	final isInline: Bool;
	final metaNames: Array<String>;
	final metaOwnLine: Bool;
}

/**
 * Where a member sits inside a branched `#if` / `#elseif` / `#else` / `#end` construct.
 * The grammar flattens EVERY branch into one `Conditional` node, so the branch a member
 * was declared in is recovered from the construct's directive lines (`assignBranches`)
 * and carried here - it is part of the member's identity, not layout the sort may drop.
 * `opens` is the construct's whole branch shape, shared by all its members: `opens[k - 1]`
 * is the directive text opening branch `k` (branch 0 is opened by the `#if` itself), so
 * two constructs merge into one block only when their shapes are equal. A negative
 * `index` marks a construct `assignBranches` refused to model - the reorder bails on it.
 */
typedef BranchInfo = { var index: Int; var opens: Array<String>; }

/**
 * The canonical member-order ranks - a smaller rank sorts earlier. Fields precede
 * the constructor precede accessors precede methods; within each group public
 * precedes private; static fields lead (immutable `final` / constant before mutable
 * `var`), static methods trail, led by the static accessors. Non-static property fields (those with a `(get, set)`-style
 * accessor clause) sub-split ahead of the plain fields: a read-only property (stored read)
 * before a getter property, both before the `final` field, before the plain `var`. A
 * `EnumValue` is outside the ladder: a value of an enum abstract sorts before every other member and keeps its source
 * order among the values, because that order is the abstract's auto-numbering. A
 * distinct type rather than a bare `Int` so a rank can never be confused with an unrelated
 * count; the two `@:op` forwards give it the `<` ordering and `-` difference that the sort
 * comparator and `MemberOrder.outOfOrder` need (Haxe otherwise forbids ordered comparison on an
 * abstract).
 */
enum abstract MemberRank(Int) {

	final EnumValue = -1;
	final StaticPublicImmutableField = 0;
	final StaticPublicMutableField = 1;
	final StaticPrivateImmutableField = 2;
	final StaticPrivateMutableField = 3;
	final PublicReadOnlyProperty = 4;
	final PublicGetterProperty = 5;
	final PublicImmutableField = 6;
	final PublicMutableField = 7;
	final PrivateReadOnlyProperty = 8;
	final PrivateGetterProperty = 9;
	final PrivateImmutableField = 10;
	final PrivateMutableField = 11;
	final Constructor = 12;
	final Accessor = 13;
	final PublicMethod = 14;
	final PrivateMethod = 15;
	final StaticAccessor = 16;
	final StaticPublicMethod = 17;
	final StaticPrivateMethod = 18;

	@:op(A < B)
	static function lt(a: MemberRank, b: MemberRank): Bool;

	@:op(A - B)
	static function sub(a: MemberRank, b: MemberRank): Int;

}

/**
 * The COLLECTION half of `member-order`: turning a container's raw child list into the
 * `OrderedMember` slots the check and its autofix then reason over. It owns the member
 * MODEL the whole rule speaks in — `OrderedMember`, `BranchInfo`, `MemberRank` — and
 * every answer read off the raw children: a member's canonical rank, its full source slot, the `#if`
 * condition stack it was declared under, which branch of the construct it sits in, and whether that
 * construct has a branch shape the model refuses (`hasUnmodelledElse`).
 *
 * Split out of `MemberOrder`, which keeps the questions asked OF the collected slots
 * (are they in order, is reordering safe, how are they spaced, how is the region rebuilt).
 */
@:nullSafety(Strict) final class MemberSlots {

	/** The branch a member sits in - 0 for an unconditional member or for the then-branch of a construct. */
	public static inline function branchIndexOf(m: OrderedMember): Int {
		final b: Null<BranchInfo> = m.branch;
		return b == null ? 0 : b.index;
	}

	/**
	 * A member's construct branch shape, `''` when it is in none - part of
	 * the block key, so only same-shaped constructs merge into one block.
	 */
	public static inline function branchSignatureOf(m: OrderedMember): String {
		final b: Null<BranchInfo> = m.branch;
		return b == null ? '' : b.opens.join('\n');
	}

	/** The branch-opening directives of a member's construct, empty when it is in none: `opens[k - 1]` opens branch `k`. */
	public static inline function branchOpensOf(m: OrderedMember): Array<String> {
		final b: Null<BranchInfo> = m.branch;
		return b == null ? [] : b.opens;
	}

	/** The scan of `source` for a caller that asks for no property accessor and no legacy enum-abstract value. */
	public static function plainScan(source: String, shape: RefShape, metas: MetaShape, regions: Array<LexRegion>): SlotScan {
		return {
			source: source,
			shape: shape,
			metas: metas,
			comments: SourceComments.collectCommentTokens(regions),
			directives: CondDirectives.scan(source, shape, () -> regions),
			accessors: [],
			valueStarts: []
		};
	}

	/**
	 * Collect `container`'s members in source (pre-order) order with each member's
	 * rank and full slot span, descending into `#if` conditional regions so a guarded
	 * member is recorded with the condition it is declared under (see `collectInto`).
	 */
	public static function collectMembers(container: QueryNode, scan: SlotScan): Array<OrderedMember> {
		final out: Array<OrderedMember> = [];
		collectInto(out, container, scan, [], null);
		markGapDirectives(out, scan.source, scan.directives, scan.shape);
		final hosted: Bool = container.kind == scan.shape.enumAbstractDeclKind;
		for (m in out) if (isPlainValueRank(m) && (hosted || EnumAbstractForms.isValue(m.node.span, scan.valueStarts))) m.rank = EnumValue;
		MemberDocs.mark(out);
		return out;
	}

	/**
	 * Whether the container holds an `#else` / `#elseif` the branch model could not absorb: a
	 * construct `assignBranches` refused, or a directive between two members that are not an
	 * ascending branch pair of ONE construct. `opens` is compared by identity because
	 * `assignBranches` hands every member of a construct the same array - two constructs of
	 * equal shape are still two constructs, and a directive between them is not a branch
	 * boundary. A construct whose FIRST branch is empty lands here too: its directive then sits
	 * between an outside member and an inside one, which no branch pair explains.
	 */
	public static function hasUnmodelledElse(members: Array<OrderedMember>): Bool {
		for (m in members) {
			final b: Null<BranchInfo> = m.branch;
			if (b != null && b.index < 0) return true;
		}
		for (i in 0...members.length - 1) if (members[i + 1].branchBefore) {
			final before: Null<BranchInfo> = members[i].branch;
			final after: Null<BranchInfo> = members[i + 1].branch;
			// A construct whose FIRST branch is empty puts its own `#if` AND the
			// openings it skips in this gap. The directives then belong to the
			// construct `after` is in, not to a boundary between two walked members,
			// so the gap is accounted for as long as the gap OPENS that construct.
			if (after != null && after.index > 0 && members[i + 1].gapOpenFrom >= 0) continue;
			if (before == null || after == null) return true;
			if (before.opens != after.opens || after.index <= before.index) return true;
		}
		return false;
	}

	/** Whether two members sit in different branches of one `#if` construct, so no build declares both and neither follows the other. */
	public static function areAlternatives(a: OrderedMember, b: OrderedMember): Bool {
		return a.regionFrom == b.regionFrom && branchIndexOf(a) != branchIndexOf(b);
	}

	/**
	 * Whether every member of `bucket` carries the same rank - the first gate a conditional block passes to sort by its
	 * content. A mixed-rank bucket stays pinned: the block moves as one unit or not at all, and atomicity beats ordering.
	 */
	public static function uniformRank(bucket: Array<OrderedMember>): Bool {
		return bucket.foreach(m -> m.rank == bucket[0].rank);
	}

	/**
	 * Whether every member of `bucket` is an `inline` FIELD - the block then holds nothing but
	 * compile-time constants, and leads the plain members of its rank instead of trailing them.
	 * A single non-inline member is enough to disqualify it: the block moves as one unit, so a
	 * mixed block has no sub-order of its own. Methods and accessors are excluded even when
	 * `inline`, so a guarded platform implementation keeps going to its section end and a get/set
	 * pair keeps its source adjacency.
	 */
	public static function uniformInline(bucket: Array<OrderedMember>): Bool {
		return bucket.foreach(m -> m.isField && m.isInline);
	}

	/**
	 * Every byte range a rebuild re-emits verbatim - each member's own slot plus its absorbed
	 * lead doc - from-sorted for the linear scan `uncoveredIsDirectiveOnly` does over it.
	 */
	public static function coveredSlotSpans(members: Array<OrderedMember>): Array<Span> {
		final covered: Array<Span> = [];
		for (m in members) {
			covered.push(m.span);
			if (m.leadTrivia.length > 0) covered.push(new Span(m.leadFrom, m.leadFrom + m.leadTrivia.length));
		}
		covered.sort(Span.byFrom);
		return covered;
	}

	/**
	 * Whether `m` is a plain stored field of an enum abstract - a non-`static` `var` / `final` with no accessor clause -
	 * which is a VALUE: its position fixes the auto-numbering of an `Int` abstract, so it never changes rank group or order.
	 */
	private static inline function isPlainValueRank(m: OrderedMember): Bool {
		return m.rank == PublicImmutableField || m.rank == PublicMutableField || m.rank == PrivateImmutableField
			|| m.rank == PrivateMutableField;
	}

	/** The canonical-order rank of a member given its static / public flags and whether it is a field. */
	private static function rankOf(
		node: QueryNode, isStatic: Bool, isPublic: Bool, isField: Bool, accessors: Map<Int, Bool>, shape: RefShape
	): MemberRank {
		if (isField) return fieldRankOf(node, isStatic, isPublic, accessors, shape);
		final name: String = node.name ?? '';
		return if (shape.constructorName != null && name == shape.constructorName)
			Constructor
		else if (isAccessor(name, shape))
			(isStatic ? StaticAccessor : Accessor)
		else if (isStatic)
			(isPublic ? StaticPublicMethod : StaticPrivateMethod)
		else
			(isPublic ? PublicMethod : PrivateMethod);
	}

	/**
	 * The canonical-order rank of a FIELD: mutability splits stored fields, and a span present in
	 * the accessor map marks the declaration as a property slot ranked by its getter/read-only form.
	 */
	private static function fieldRankOf(
		node: QueryNode, isStatic: Bool, isPublic: Bool, accessors: Map<Int, Bool>, shape: RefShape
	): MemberRank {
		final mutable: Bool = (shape.mutableFieldDeclKinds ?? []).contains(node.kind);
		if (isStatic) return if (!mutable)
			(isPublic ? StaticPublicImmutableField : StaticPrivateImmutableField)
		else if (isPublic)
			StaticPublicMutableField
		else
			StaticPrivateMutableField;
		final span: Null<Span> = node.span;
		if (span == null || !accessors.exists(span.from)) return if (!mutable)
			(isPublic ? PublicImmutableField : PrivateImmutableField)
		else if (isPublic)
			PublicMutableField
		else
			PrivateMutableField;
		final getter: Bool = accessors[span.from] == true;
		return if (isPublic)
			(getter ? PublicGetterProperty : PublicReadOnlyProperty)
		else if (getter)
			PrivateGetterProperty
		else
			PrivateReadOnlyProperty;
	}

	/** Whether `name` begins with a property-accessor prefix (`get_` / `set_`). */
	private static function isAccessor(name: String, shape: RefShape): Bool {
		return shape.accessorMethodPrefixes != null && shape.accessorMethodPrefixes.exists(prefix -> name.startsWith(prefix));
	}

	/**
	 * Collect `parent`'s direct member declarations into `out` in source (pre-order)
	 * order, descending into `conditionalMemberKind` (`#if`) regions so each guarded
	 * member is recorded with the condition it is declared under. `condStack` holds the
	 * enclosing `#if` condition conjuncts (an identical conjunct is deduped, collapsing
	 * a redundant `#if X` nested in `#if X`); `outerCond` is the outermost enclosing
	 * conditional's span - the rebuild-region bound for every member under it. On the way
	 * out of each conditional, `assignBranches` recovers which `#elseif` / `#else` branch
	 * each of its members sits in, since the parse tree carries no branch structure.
	 */
	private static function collectInto(
		out: Array<OrderedMember>, parent: QueryNode, scan: SlotScan, condStack: Array<String>, outerCond: Null<Span>
	): Void {
		final source: String = scan.source;
		final shape: RefShape = scan.shape;
		final members: Array<String> = shape.memberDeclKinds ?? [];
		final visibility: Array<String> = shape.visibilityModifierKinds ?? [];
		final staticKind: Null<String> = shape.staticModifierKind;
		final defaultVis: String = shape.defaultVisibilityModifierText ?? '';
		final condKind: Null<String> = shape.conditionalMemberKind;
		final metaKinds: Array<String> = scan.metas.metaKinds;
		final inlineKind: Null<String> = shape.inlineModifierKind;
		var isStatic: Bool = false;
		var isPublic: Bool = false;
		var isInline: Bool = false;
		var metaNames: Array<String> = [];
		var metaOwnLine: Bool = false;
		var afterMeta: Bool = false;
		inline function resetModifiers(): Void {
			isStatic = false;
			isPublic = false;
			isInline = false;
			metaNames = [];
			metaOwnLine = false;
			afterMeta = false;
		}
		// Metadata stands on a line of its own when a node after one of its annotations, inside the run or after it, starts a line.
		inline function noteBreak(next: QueryNode, isMeta: Bool): Void {
			final s: Null<Span> = next.span;
			if (afterMeta && s != null && startsOwnLine(source, s.from)) metaOwnLine = true;
			afterMeta = isMeta;
		}
		for (child in parent.children) {
			if (condKind != null && child.kind == condKind) {
				if (collectConditional(out, child, scan, condStack, outerCond))
					resetModifiers();
				else
					metaNames = metaNames.concat(tagsOf(child, metaKinds));
			} else if (members.contains(child.kind)) {
				noteBreak(child, false);
				final head: MemberHead = {
					isStatic: isStatic,
					isPublic: isPublic,
					isInline: isInline,
					metaNames: metaNames,
					metaOwnLine: metaOwnLine
				};
				pushMember(out, child, parent, scan, head, condStack, outerCond);
				resetModifiers();
			} else {
				if (staticKind != null && child.kind == staticKind) isStatic = true;
				if (inlineKind != null && child.kind == inlineKind) isInline = true;
				if (metaKinds.contains(child.kind)) {
					metaNames = metaNames.concat(tagsOf(child, metaKinds));
					noteBreak(child, true);
				} else {
					noteBreak(child, false);
				}
				if (visibility.contains(child.kind)) {
					final s: Null<Span> = child.span;
					if (s != null && source.substring(s.from, s.to).trim() != defaultVis) isPublic = true;
				}
			}
		}
	}

	/** The names of the annotations `node` is or holds: a conditional prefix wraps each of its own in a nameless node. */
	private static function tagsOf(node: QueryNode, metaKinds: Array<String>): Array<String> {
		final name: Null<String> = node.name;
		return name != null && metaKinds.contains(node.kind) ? [name] : node.children.flatMap(child -> tagsOf(child, metaKinds));
	}

	/**
	 * Collect one conditional (`#if`) region's members into `out`, conjoining its condition onto
	 * `condStack` (an identical conjunct is deduped, collapsing a redundant `#if X` nested in
	 * `#if X`), then recover each member's branch. Answers whether the region declared anything: a
	 * region that declared NOTHING is a conditional MODIFIER prefix of the member that follows it
	 * (`#if !flash inline #end public function f`), already folded into that member's slot by
	 * `declGroupSpan` - so the caller's modifier flags, read before the guard, must survive it.
	 */
	private static function collectConditional(
		out: Array<OrderedMember>, child: QueryNode, scan: SlotScan, condStack: Array<String>, outerCond: Null<Span>
	): Bool {
		final span: Null<Span> = child.span;
		final cond: Null<String> = extractConditionText(child, scan.source, scan.directives, scan.shape);
		final nextStack: Array<String> = cond != null && !condStack.contains(cond) ? condStack.concat([cond]) : condStack;
		final firstIdx: Int = out.length;
		collectInto(out, child, scan, nextStack, outerCond ?? span);
		if (out.length == firstIdx) return false;
		if (span != null) {
			absorbLeadDoc(out, firstIdx, scan.source, scan.comments, span.from);
			assignBranches(out, firstIdx, span, scan.source, scan.directives, scan.shape);
		}
		return true;
	}

	/**
	 * The `#if` condition text of a conditional-member node, whitespace-normalised, or
	 * null. The condition ends at the first newline after `#if` (it is a single-line
	 * directive) or at the first member, whichever comes first — so a doc comment that
	 * sits between the `#if` line and the first member is NOT captured into the condition.
	 */
	private static function extractConditionText(
		node: QueryNode, source: String, directives: Array<CondDirective>, shape: RefShape
	): Null<String> {
		final span: Null<Span> = node.span;
		final ifKeyword: Null<String> = shape.conditionalIfKeyword;
		if (span == null || ifKeyword == null) return null;
		final opener: Null<CondDirective> = CondDirectives.firstOf(directives, ifKeyword, span.from);
		return opener == null ? null : CondDirectives.normalizedCondition(source, opener);
	}

	/**
	 * Join condition conjuncts into one parenthesised `#if` expression. Each conjunct is
	 * itself parenthesised unless already balanced-parenthesised, and the whole is wrapped
	 * in an outer pair — the grammar's `#if` accepts a single (parenthesised) condition, not
	 * a bare top-level `&&`, so `((A) && (B))`, never `(A) && (B)`.
	 */
	private static function joinConds(stack: Array<String>): String {
		return stack.length == 1 ? stack[0] : '(${stack.map(parenthesiseConjunct).join(' && ')})';
	}

	/** Wrap `cond` in parentheses unless it is already a single balanced parenthesised group. */
	private static function parenthesiseConjunct(cond: String): String {
		return cond.wrappedInParens() ? cond : '($cond)';
	}

	/**
	 * Attach a doc/comment block sitting on the lines immediately before a conditional's
	 * `#if` (the parser puts it outside the conditional) to the conditional's first
	 * member `out[firstIdx]`, so the rebuild re-emits it with that member inside the
	 * regenerated `#if`. Extends the member's rebuild-region start back over the block.
	 */
	private static function absorbLeadDoc(
		out: Array<OrderedMember>, firstIdx: Int, source: String, comments: Array<{ from: Int, to: Int, isLine: Bool }>, ifPos: Int
	): Void {
		final ifLineStart: Int = SourceText.lineStartOf(source, ifPos);
		final leadFrom: Int = SourceComments.leadingCommentBlockStart(source, comments, ifPos);
		if (leadFrom >= ifLineStart) return;
		out[firstIdx].leadTrivia = source.substring(leadFrom, ifLineStart);
		out[firstIdx].leadFrom = leadFrom;
		if (leadFrom < out[firstIdx].regionFrom) out[firstIdx].regionFrom = leadFrom;
	}

	/**
	 * Build and push the `OrderedMember` for member `child` of `parent`, ranked under the running
	 * modifier flags and the `condStack` condition. The slot ends at the member's OWN last code byte
	 * (`ownSourceEnd`), never at wherever the parser left the node span.
	 */
	private static function pushMember(
		out: Array<OrderedMember>, child: QueryNode, parent: QueryNode, scan: SlotScan, head: MemberHead, condStack: Array<String>,
		outerCond: Null<Span>
	): Void {
		final span: Null<Span> = child.span;
		if (span == null) return;
		final source: String = scan.source;
		final shape: RefShape = scan.shape;
		final comments: Array<{ from: Int, to: Int, isLine: Bool }> = scan.comments;
		final group: Span = ElementSpan.declGroupSpan(child, parent, span);
		final own: Span = new Span(group.from, ownSourceEnd(source, comments, group.from, group.to));
		final full: Span = SourceComments.memberTriviaSpan(source, own, comments);
		final isField: Bool = (shape.fieldDeclKinds ?? []).contains(child.kind);
		final region: Span = outerCond ?? full;
		out.push({
			node: child,
			rank: rankOf(child, head.isStatic, head.isPublic, isField, scan.accessors, shape),
			index: out.length,
			span: full,
			isField: isField,
			isStatic: head.isStatic,
			isInline: head.isInline,
			metaNames: head.metaNames,
			fixedOrder: false,
			metaOwnLine: head.metaOwnLine,
			initNode: isField && child.children.length > 0 ? child.children[0] : null,
			condition: condStack.length == 0 ? null : joinConds(condStack),
			branch: null,
			regionFrom: region.from,
			regionTo: region.to,
			leadTrivia: '',
			leadFrom: full.from,
			branchBefore: false,
			gapOpenFrom: -1,
			gapCloseTo: -1,
			documented: false,
			docShared: false,
			leadComments: [ for (c in comments) if (c.from >= full.from && c.to <= own.from) source.substring(c.from, c.to) ]
		});
	}

	/**
	 * Recover the branch layout of the `#if` / `#elseif` / `#else` / `#end` construct spanning
	 * `constructSpan` and record it on the members `collectInto` just pushed (`out[firstIdx...]`).
	 * The grammar exposes NO branch structure - every branch's members arrive as flat children of
	 * one `Conditional` node - so the boundaries come from the directive lines in the construct's
	 * own source, the same textual read `extractConditionText` already does for the condition.
	 * An unbranched construct is left alone: `branch` stays null, which is today's shape.
	 *
	 * Records a negative `index` (which bails the reorder) when the construct is not a flat,
	 * single-section branch set: a nested conditional inside a branch, an already-branched nested
	 * construct, members spread over more than one section, or a condition text that could not be
	 * read. A rebuild would then have to split the construct across sections, emit a branch with no
	 * members, or emit branches under no `#if` at all - none worth the risk of rewriting
	 * conditional compilation.
	 */
	private static function assignBranches(
		out: Array<OrderedMember>, firstIdx: Int, constructSpan: Span, source: String, directives: Array<CondDirective>, shape: RefShape
	): Void {
		final opens: Array<{ at: Int, text: String }> = [
			for (o in branchOpenings(constructSpan, source, directives, shape)) if (!insideAnyMember(out, firstIdx, o.at)) o
		];
		if (opens.length == 0) return;
		final texts: Array<String> = opens.map(o -> o.text);
		final condition: Null<String> = out[firstIdx].condition;
		if (condition == null || !isFlatBranchSet(out, firstIdx, condition)) {
			final refused: BranchInfo = { index: -1, opens: texts };
			for (i in firstIdx ... out.length) out[i].branch = refused;
			return;
		}
		for (i in firstIdx ... out.length) {
			final decl: Null<Span> = out[i].node.span;
			final at: Int = decl != null ? decl.from : out[i].span.from;
			final index: Int = opens.count(o -> o.at < at);
			out[i].branch = { index: index, opens: texts };
		}
	}

	/** Every `#elseif` / `#else` directive line inside `constructSpan`, in source order - each opens the next branch. */
	private static function branchOpenings(
		constructSpan: Span, source: String, directives: Array<CondDirective>, shape: RefShape
	): Array<{ at: Int, text: String }> {
		final keywords: Array<String> = shape.conditionalElseKeywords ?? [];
		return [
			for (d in CondDirectives.startingIn(directives, constructSpan.from, constructSpan.to))
				if (keywords.contains(d.keyword)) { at: SourceText.lineStartOf(source, d.span.from), text: CondDirectives.text(source, d) }
		];
	}

	/**
	 * Whether `at` falls inside one of the member slots `out[firstIdx...]`
	 * - a directive in a member's own body is not a branch boundary.
	 */
	private static function insideAnyMember(out: Array<OrderedMember>, firstIdx: Int, at: Int): Bool {
		for (i in firstIdx ... out.length) if (at >= out[i].span.from && at < out[i].span.to) return true;
		return false;
	}

	/**
	 * Whether `out[firstIdx...]` is ONE flat, single-section branch set: no member under a
	 * nested conditional, none already branched, none whose rank crosses into another section.
	 */
	private static function isFlatBranchSet(out: Array<OrderedMember>, firstIdx: Int, condition: Null<String>): Bool {
		for (i in firstIdx ... out.length) if (out[i].branch != null || out[i].condition != condition) return false;
		return true;
	}

	/**
	 * The end of a member's OWN source, with any trailing trivia the PARSER folded into its node
	 * span cut back off. Two expression-body shapes carry a span that reaches the NEXT member's
	 * first token - on this grammar a body that is an `if` or a `for` (`function f():Void
	 * if (c) g();`), where the optional-tail lookahead scans past the trivia - so the slot swallows
	 * that member's leading doc comment and the two slots OVERLAP. An overlap is silent and
	 * catastrophic downstream: `MemberSpacing.hasNonWhitespaceGap` reads the gap through
	 * `String.substring`, which SWAPS reversed bounds and so reports the swallowed comment as a
	 * non-whitespace gap, routing the container to the in-place swap path, where two overlapping
	 * edits splice into text that does not parse.
	 *
	 * Trailing whitespace and any comment block that starts on its OWN line are cut; a comment on
	 * the declaration's LAST line stays, which is the trailing `// note` `memberTriviaSpan`
	 * deliberately absorbs. `from` is only a floor - a slot is never trimmed away entirely.
	 */
	private static function ownSourceEnd(source: String, comments: Array<{ from: Int, to: Int, isLine: Bool }>, from: Int, to: Int): Int {
		var end: Int = to;
		while (true) {
			var code: Int = end;
			while (code > from && source.isSpace(code - 1)) code--;
			if (code <= from) return end;
			final block: Null<{ from: Int, to: Int, isLine: Bool }> = commentEndingAt(comments, code);
			if (block == null || block.from <= from || !startsOwnLine(source, block.from)) return code;
			end = block.from;
		}
	}

	/** The comment token ending exactly at `at`, or null. */
	private static function commentEndingAt(comments: Array<CommentTok>, at: Int): Null<CommentTok> {
		return comments.find(c -> c.to == at);
	}

	/** Whether only indentation precedes `at` on its line - the comment starting there is the line's own, not a trailing note. */
	private static function startsOwnLine(source: String, at: Int): Bool {
		var i: Int = at;
		while (i > 0 && (source.charAt(i - 1) == ' ' || source.charAt(i - 1) == '\t')) i--;
		return i == 0 || source.charAt(i - 1) == '\n';
	}

	/**
	 * Record on each member whether a branch or an opener directive stands in the gap between its predecessor and it.
	 * The gap is the inter-member trivia only, never a member's own source, so a directive inside a member body is
	 * not read as a boundary.
	 */
	private static function markGapDirectives(
		members: Array<OrderedMember>, source: String, directives: Array<CondDirective>, shape: RefShape
	): Void {
		final branches: Array<String> = shape.conditionalElseKeywords ?? [];
		for (i in 1...members.length) {
			final from: Int = members[i - 1].span.to;
			final to: Int = members[i].span.from;
			if (from > to) continue;
			final m: OrderedMember = members[i];
			for (d in CondDirectives.startingIn(directives, from, to)) {
				final lineFrom: Int = Std.int(Math.max(from, SourceText.lineStartOf(source, d.span.from)));
				final alone: Bool = source.substring(lineFrom, d.span.from).trim() == '';
				if (branches.contains(d.keyword)) m.branchBefore = true;
				if (d.keyword == shape.conditionalIfKeyword && alone && m.gapOpenFrom < 0) m.gapOpenFrom = lineFrom;
				if (d.keyword != shape.conditionalEndKeyword || !alone || !CondDirectives.endsItsLine(source, d.span.to)) continue;
				final newline: Int = source.indexOf('\n', d.span.to);
				m.gapCloseTo = newline < 0 || newline > to ? to : newline;
			}
		}
	}

}
