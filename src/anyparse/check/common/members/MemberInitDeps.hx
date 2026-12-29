package anyparse.check.common.members;

import anyparse.check.common.members.MemberSlots.OrderedMember;
import anyparse.check.scan.CheckScan;
import anyparse.query.MemberKinds;
import anyparse.query.OccurrenceScan;
import anyparse.query.Refs;

using anyparse.util.Arrays;

/**
 * One member pair whose CURRENT relative order the init phase fixes: `before` must keep running
 * before `after`, and `kind` names the dependency that says so.
 */
typedef InitOrderConstraint = { var before: OrderedMember; var after: OrderedMember; var kind: InitConstraintKind; }

/** Which initializer dependency pins an `InitOrderConstraint`'s pair in its current order. */
enum abstract InitConstraintKind(Int) {

	/** One of the pair's initializers READS the other field, so swapping them changes what it sees. */
	final SiblingRead = 0;

	/** One of the pair initializes with a side effect, so swapping them runs the two in the other order. */
	final SideEffect = 1;

}

/**
 * The INITIALIZER-DEPENDENCY layer of `member-order`: the one reason a reorder of a type's
 * members can change behaviour, asked as three questions and nothing else.
 *
 * Field initializers run in declaration order - statics at class-load, instance fields in the
 * constructor, two independent phases - so moving a member past another is observable exactly
 * when one of them initializes a field whose initializer has a side effect, or reads a
 * same-phase sibling. Everything here answers some form of that, and everything here reads the
 * same three things to do it: a member's `initNode` / `isField` / `isStatic` / `isInline`, the
 * container's source text, and the grammar `RefShape` naming the node kinds an initializer may
 * not contain. Nothing here reads a rank, a section, a sort plan, a `#if` condition or a
 * directive - which is what makes it a layer below both of `MemberOrder`'s families rather
 * than a third family beside them.
 *
 * Three unrelated callers, one per path, which is the other half of the same evidence: the
 * REPORT path asks `initReadsSibling` for the one pair it must skip, the PLAN path asks
 * `blockInitInert` whether a conditional block may take a content rank, and the FIX path asks `orderConstraints`
 * which member pairs the init phase pins in their current relative order. None of them reads config, so the
 * gates cannot disagree - `MemberOrder`'s standing requirement, and the reason the shared
 * `unsafeInitKinds` list lives here as ONE list rather than once per caller.
 *
 * Split out of `MemberOrder`, which keeps the ordering model itself (ranks, sections, the sort
 * plan, the conditional-region rebuild), as `MemberSlots` earlier took the collection half.
 */
@:nullSafety(Strict) final class MemberInitDeps {

	/**
	 * Whether no field initializer ties `block` to a position in the container. Refuses in BOTH
	 * directions: a field inside the block whose initializer has a side effect (call / allocation /
	 * assignment) or reads another field of the container, and a field OUTSIDE the block whose
	 * initializer reads a field inside it - moving the block would then change what an initializer
	 * sees. Deliberately independent of the `movableArglessNew` option, since `compareOrder` is
	 * shared by the report path, which resolves no per-file config.
	 */
	public static function blockInitInert(block: Array<OrderedMember>, all: Array<OrderedMember>, shape: RefShape, source: String): Bool {
		final unsafe: Array<String> = CheckScan.mutationKinds(shape);
		for (m in block) {
			final init: Null<QueryNode> = m.initNode;
			if (!m.isField || init == null) continue;
			if (MemberKinds.subtreeContainsAnyKind(init, unsafe)) return false;
			if (readsAnyFieldName(init, all, m, source)) return false;
		}
		for (g in all) {
			final init: Null<QueryNode> = g.initNode;
			if (!g.isField || init == null || block.contains(g)) continue;
			if (readsAnyFieldName(init, block, g, source)) return false;
		}
		return true;
	}

	/**
	 * Every member pair whose CURRENT relative order the init phase fixes, so a reorder can be built
	 * as a linear extension of them instead of being refused whole. Two kinds, the same two questions
	 * the flip bails used to ask of one candidate permutation: a field initializer that READS a
	 * same-phase sibling (`SiblingRead`), and a side-effecting field initializer beside another
	 * INITIALIZED non-inline field of the same phase (`SideEffect`). Exempt as partners in both: an
	 * init-less field (it contributes no code to the init phase) and an `inline` field (this
	 * grammar's language requires an inline variable's initializer to be a constant, so it is folded
	 * at compile time - a grammar supplying `inlineModifierKind` without that guarantee must not
	 * share the exemption), and a field whose initializer assigns it ITS OWN DEFAULT, which for a target-agnostic answer
	 * means a `null` into a nullable-typed field (see `initializesToDeclaredDefault`: the assignment runs, but no ordering of
	 * it against another initializer is observable). Under `movableArglessNew` a pure argless-`new` allocation is not counted
	 * side-effecting (see `sideEffecting`).
	 *
	 * Neither question asks where the pair would END UP - `before` and `after` are the pair's own
	 * source positions - which is what makes the answer permutation-independent, the sort's INPUT
	 * rather than its judge.
	 *
	 * `SiblingRead` pairs are emitted FIRST because `initPin` names the decline after the first
	 * constraint of the direction it looks in: a field that reads its sibling almost always also
	 * carries a call, so the coarser sentence would otherwise be told for a member whose real
	 * constraint is a NAMED dependency on the field above it.
	 */
	public static function orderConstraints(
		members: Array<OrderedMember>, shape: RefShape, source: String, movableArglessNew: Bool
	): Array<InitOrderConstraint> {
		final out: Array<InitOrderConstraint> = [
			for (m in members) for (g in members) if (initReadsSibling(m, g, source)) constraintOf(m, g, SiblingRead)
		];
		final unsafe: Array<String> = CheckScan.mutationKinds(shape);
		final fields: Array<OrderedMember> = [ for (m in members) if (m.isField) m ];
		for (f in fields)
			if (sideEffecting(f, unsafe, shape, source, movableArglessNew))
				for (g in fields)
					if (
						g.node != f.node && f.isStatic == g.isStatic && g.initNode != null && !g.isInline
						&& !initializesToDeclaredDefault(g, shape)
					)
						out.push(constraintOf(f, g, SideEffect));
		return out;
	}

	/**
	 * Whether `owner`'s field initializer READS the sibling field `target` — the one dependency a
	 * member order can carry, since a same-phase field initialized from another one must run
	 * after it.
	 *
	 * The single answer to that question, asked from both paths: the fix path's
	 * `orderConstraints` turns it into an EDGE the reorder must respect, and
	 * `MemberOrder.outOfOrder` pairs it with adjacency to drop ONE report. Neither reads config, so the
	 * two gates cannot disagree — the class doc's standing requirement.
	 *
	 * `target` must be an initialized, NON-inline field of the same static phase: an `inline`
	 * constant is substituted at compile time and has no initialization order to violate, an
	 * uninitialized field cannot be read too early, and a static and an instance field never
	 * share an initialization phase. The read test is a word-boundary occurrence scan over
	 * `owner`'s initializer span — the same conservative scan the fix path always used.
	 */
	public static function initReadsSibling(owner: OrderedMember, target: OrderedMember, source: String): Bool {
		final init: Null<QueryNode> = owner.initNode;
		if (init == null) return false;
		final span: Null<Span> = init.span;
		final name: Null<String> = target.node.name;
		return span != null && name != null && target.isField && !target.isInline && target.initNode != null && target.node != owner.node
			&& target.isStatic == owner.isStatic
			&& OccurrenceScan.referencedInRange(source, name, span.from, span.to, []);
	}

	/**
	 * The first field declared after `owner`, in its initialization phase, that `owner`'s initializer READS while it runs:
	 * an identifier `Refs` binds to that field's declaration, or an `<ownerType>.name` access, in the
	 * initializer or in the body of a same-phase method it calls (transitively). The precise twin of the
	 * conservative `initReadsSibling`, for a caller that REPORTS: a word in a string, a comment or an object-literal key,
	 * and another type's member, are not reads, and a read inside a `deferredKinds` subtree (a function literal) runs when
	 * it is called. Only an initialized, non-inline field has an order to violate. Null when there is none.
	 */
	public static function firstEarlyRead(
		owner: OrderedMember, members: Array<OrderedMember>, ownerType: Null<String>, tree: QueryNode, shape: RefShape,
		deferredKinds: Array<String>
	): Null<OrderedMember> {
		final init: Null<QueryNode> = owner.initNode;
		if (init == null) return null;
		function later(m: Null<OrderedMember>): Bool {
			return m != null && m.isField && !m.isInline && m.initNode != null && m.isStatic == owner.isStatic && m.index > owner.index;
		}
		final entered: Array<OrderedMember> = [];
		function memberAt(node: QueryNode): Null<OrderedMember> {
			return memberNamed(node, members, ownerType, tree, shape);
		}
		function walk(node: QueryNode): Null<OrderedMember> {
			if (deferredKinds.contains(node.kind)) return null;
			final kids: Array<QueryNode> = node.children;
			final read: Null<OrderedMember> = memberAt(node);
			if (later(read)) return read;
			// A method of the same phase the initializer calls runs its body right there.
			final ran: Null<OrderedMember> = node.kind == shape.callKind && kids.length > 0 ? memberAt(kids[0]) : null;
			if (ran != null && !ran.isField && ran.isStatic == owner.isStatic && !entered.contains(ran)) {
				entered.push(ran);
				final found: Null<OrderedMember> = walk(ran.node);
				if (found != null) return found;
			}
			return kids.findMap(walk);
		}
		return walk(init);
	}

	/**
	 * The sentence a container declines with when the init phase pins it, one per constraint kind -
	 * the same two the whole-container flip bails returned, since the reader's question is unchanged.
	 */
	public static function initPinReason(kind: InitConstraintKind): String {
		return switch kind {
			case SiblingRead:
				'the order is pinned: a field initializer here reads a sibling field the reorder would move BELOW it, which '
					+ 'would read it before it is initialized';
			case SideEffect:
				'the order is pinned: the reorder would flip a side-effecting field initializer past another initialized '
					+ 'same-phase field, which runs the two in the other order';
		}
	}

	/**
	 * The init-phase constraint that leaves this reorder nothing to do, or null when it can still move
	 * something. Two shapes reach it and both are one fact to a reader: `sorted` VIOLATES a constraint
	 * - only a container whose conditional blocks must stay atomic produces one, since that falls back
	 * to the canonical order - or `sorted` IS the source order back again while the canonical order
	 * wanted something else, so every improvement it wanted was pinned.
	 *
	 * It names the first constraint holding the REPORTED member below another one, or else the first
	 * holding it above one (a narrowed run also reports a member standing above the one it should
	 * follow), so the finding is told about its own pin; with none holding it the container's first
	 * constraint still names the gate that closed, which beats a finding that says nothing.
	 */
	public static function initPin(
		canonical: Array<OrderedMember>, sorted: Array<OrderedMember>, reported: OrderedMember, constraints: Array<InitOrderConstraint>
	): Null<InitOrderConstraint> {
		final at: Array<Int> = [ for (_ in sorted) 0 ];
		for (i => m in sorted) at[m.index] = i;
		final violated: Null<InitOrderConstraint> = constraints.find(c -> at[c.after.index] < at[c.before.index]);
		return if (violated != null)
			violated
		else if (!orderUnchanged(sorted) || orderUnchanged(canonical))
			null
		else
			constraints.find(c -> c.after.node == reported.node) ?? constraints.find(c -> c.before.node == reported.node) ?? constraints[0];
	}

	/** The pair as a constraint, oriented by CURRENT source position - the order the sort must keep. */
	private static inline function constraintOf(a: OrderedMember, b: OrderedMember, kind: InitConstraintKind): InitOrderConstraint {
		return a.index < b.index ? { before: a, after: b, kind: kind } : { before: b, after: a, kind: kind };
	}

	/** Whether `order` holds every member at its own source position - the sort moved nothing. */
	private static function orderUnchanged(order: Array<OrderedMember>): Bool {
		for (i => m in order) if (m.index != i) return false;
		return true;
	}

	/**
	 * Whether `m` is a field whose initializer has a side effect (a call / `new` / assignment)
	 * that reordering could make observable. Under `movableArglessNew` a pure argless-`new`
	 * allocation is exempt (returns false) - see `isMovableAllocation`.
	 */
	private static function sideEffecting(
		m: OrderedMember, unsafe: Array<String>, shape: RefShape, source: String, movableArglessNew: Bool
	): Bool {
		final init: Null<QueryNode> = m.initNode;
		return m.isField && init != null
			&& MemberKinds.subtreeContainsAnyKind(init, unsafe)
			&& !(movableArglessNew && isMovableAllocation(init, shape, source));
	}

	/**
	 * Whether `init` is a pure argless allocation - a `new T()` whose source ends in an empty
	 * argument list `()` (the `NewLiteral` argless test). A bare `new T()` carries no argument,
	 * so it references no other field/ident bound in the class; reordering it past another field
	 * only changes the relative construction order of two INDEPENDENT allocations, unobservable
	 * without cross-init data flow (which the empty `()` rules out). The opt-in `movableArglessNew`
	 * option is the project's acceptance of that - the rationale for treating such an initializer
	 * as order-movable. An initializer with arguments, a field/param reference, or any other call
	 * is NOT of this shape (its source does not end in `()`), so it keeps blocking as before.
	 */
	private static function isMovableAllocation(init: QueryNode, shape: RefShape, source: String): Bool {
		final newExprKind: Null<String> = shape.newExprKind;
		if (newExprKind == null || init.kind != newExprKind) return false;
		final span: Null<Span> = init.span;
		return span != null && source.substring(span.from, span.to).rtrim().endsWith('()');
	}

	/**
	 * Whether `init` (the initializer of field `owner`) textually reads the name of another
	 * SAME-PHASE field in `fields` - statics initialise at class-load and instance fields in the
	 * constructor, so a cross-phase read can never observe declaration order, the same phase gate
	 * `initReadsSibling` applies. The scan is a raw identifier-boundary read, so within a phase it
	 * over-reports (a mention in a comment or a `$name` interpolation counts) - the conservative
	 * direction for a gate that must refuse anything it cannot prove independent.
	 */
	private static function readsAnyFieldName(init: QueryNode, fields: Array<OrderedMember>, owner: OrderedMember, source: String): Bool {
		final span: Null<Span> = init.span;
		if (span == null) return false;
		for (f in fields) {
			final name: Null<String> = f.node.name;
			if (
				f.isField && f.isStatic == owner.isStatic && f.node != owner.node && name != null
				&& OccurrenceScan.referencedInRange(source, name, span.from, span.to, [])
			)
				return true;
		}
		return false;
	}

	/**
	 * Whether `m`'s field initializer assigns the field ITS OWN DEFAULT value, which nothing in the
	 * init phase can observe: the field holds that value whether the assignment runs before or after
	 * any other initializer, so no ordering of the two is distinguishable by any code - including code
	 * inside a side-effecting sibling initializer that reads back into this instance. Sibling of the
	 * `isInline` exemption beside it: an inline constant is folded at compile time, a default-value
	 * assignment is a no-op at run time.
	 *
	 * NULL AND ONLY NULL, deliberately. A `= 0` into an `Int` and a `= false` into a `Bool` look like
	 * the same fact and are not: they hold only where an un-run field already reads its type zero,
	 * which is a STATIC-target property (`nonNullableTypeNames`, which would have supplied those
	 * names, says so itself), while a dynamic target leaves it null. This layer is target-agnostic
	 * infrastructure, so a latent target-dependent unsoundness costs more than the sites it would
	 * cover. A nullable field reads `null` before its initializer runs on EVERY target, and `= null`
	 * assigns `null`, so that row alone is unconditional.
	 *
	 * Keyed on the DECLARED type, never on the initializer alone - `Null<Int> = 0` is NOT exempt,
	 * since a reader sees `null` before the flip and `0` after it. Every accepted type name comes from
	 * `nullDefaultTypeNames`, i.e. from `RefShape`, so a grammar that names none gets no exemption at
	 * all. Everything else REFUSES for lack of a known default - an unannotated field (the type is
	 * inferred and this layer has no typer), a structural or function type (no nominal head), and
	 * every nominal head the shape does not name, which at this layer covers a type parameter, an enum
	 * and an abstract alike. The abstract is why that tail cannot be admitted wholesale: an `@:from`
	 * cast turns `= null` into a call no AST scan sees, so the assignment is not the no-op the
	 * exemption claims.
	 *
	 * KNOWN BOUNDARY, deliberately open. "No-op" holds against a READ of the field, not against a
	 * WRITE to it: a side-effecting initializer whose CALLEE assigns the exempted field runs before a
	 * default assignment that then clobbers it, and the two orders differ. The DIRECT spelling of that
	 * is already pinned by the `SiblingRead` arm, which sees the name in the initializer text; only the
	 * indirect one is left, and closing it needs a call graph this layer does not have.
	 */
	private static function initializesToDeclaredDefault(m: OrderedMember, shape: RefShape): Bool {
		final init: Null<QueryNode> = m.initNode;
		final declared: Null<QueryNode> = m.node.type;
		if (init == null || declared == null || init.kind != shape.nullLiteralKind) return false;
		final head: Null<String> = declared.name;
		return head != null && nullDefaultTypeNames(shape).contains(head);
	}

	/**
	 * The type names whose default value is `null`: the grammar's nullable wrappers, plus the half of
	 * its own literal types that is not a value type (Haxe's `String`). Derived rather than written,
	 * so a grammar adding a basic reference type of its own is covered by declaring its literal.
	 */
	private static function nullDefaultTypeNames(shape: RefShape): Array<String> {
		final valueTypes: Array<String> = shape.nonNullableTypeNames ?? [];
		final literals: Map<String, String> = shape.literalTypeNames ?? [];
		final out: Array<String> = (shape.nullableWrapperTypeNames ?? []).copy();
		for (name in literals) if (!valueTypes.contains(name) && !out.contains(name)) out.push(name);
		return out;
	}

	/** The member named `name` whose declaration holds the offset `binding` a `Refs` lookup answered, or null. */
	private static function declaredAt(members: Array<OrderedMember>, name: String, binding: Null<Int>): Null<OrderedMember> {
		return binding == null || binding < 0
			? null
			: members.find(m -> {
				final span: Null<Span> = m.node.span;
				m.node.name == name && span != null && binding >= span.from && binding < span.to;
			});
	}

	/** The member of `members` the identifier or `<ownerType>.name` access `node` binds, or null. */
	private static function memberNamed(
		node: QueryNode, members: Array<OrderedMember>, ownerType: Null<String>, tree: QueryNode, shape: RefShape
	): Null<OrderedMember> {
		final name: Null<String> = node.name;
		final span: Null<Span> = node.span;
		final kids: Array<QueryNode> = node.children;
		return if (name == null || span == null)
			null
		else if (node.kind == shape.identKind || node.kind == shape.stringInterpIdentKind)
			declaredAt(members, name, Refs.bindingAt(name, span.from, tree, shape))
		else if (node.kind == shape.fieldAccessKind && kids.length == 1 && kids[0].kind == shape.identKind && kids[0].name == ownerType)
			members.find(m -> m.node.name == name && m.isStatic)
		else
			null;
	}

}
