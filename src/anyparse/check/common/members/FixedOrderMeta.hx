package anyparse.check.common.members;

import anyparse.check.common.members.MemberEdges.MemberEdge;
import anyparse.check.common.members.MemberSlots.OrderedMember;
import anyparse.query.Meta;

/**
 * The one answer to "which members keep their relative source order because of their metadata": the members carrying a metadata
 * the `fixedOrderMeta` option of `member-order` lists, whose declaration order a build macro turns into behaviour.
 *
 * The listed members of a type form ONE sequence, whichever listed metadata each carries and whether it is static or not. A
 * build macro walks the field list once, so it may interleave what it generates for two of its metadata, as a dependency
 * injection builder does when it creates owned and shared services in the order they are written.
 */
@:nullSafety(Strict) final class FixedOrderMeta {

	/** Set `fixedOrder` on each of `members` annotated with one of `listed`, names without their sign (`Meta.bareName`). */
	public static function mark(members: Array<OrderedMember>, listed: Array<String>, metas: MetaShape): Void {
		for (m in members) m.fixedOrder = m.metaNames.exists(tag -> listed.contains(Meta.bareName(tag, metas)));
	}

	/** Each marked member with the next one: a sort that keeps every pair keeps the whole sequence. */
	public static function edges(members: Array<OrderedMember>): Array<MemberEdge> {
		final fixed: Array<OrderedMember> = members.filter(m -> m.fixedOrder);
		return [ for (i in 1...fixed.length) { before: fixed[i - 1].index, after: fixed[i].index } ];
	}

	/**
	 * The place of each of `members`, by source index, in the order `compare` asks for with the marked ones kept in sequence, or
	 * null when fewer than two are marked. An order that is not `writable` (it would split a conditional block) is one the fix
	 * cannot reach, so such a type is left as it stands: every member keeps the place it has.
	 */
	public static function seats(
		members: Array<OrderedMember>, compare: (OrderedMember, OrderedMember) -> Int, writable: (Array<OrderedMember>) -> Bool
	): Null<Array<Int>> {
		final kept: Array<MemberEdge> = edges(members);
		if (kept.length == 0) return null;
		final reached: Array<OrderedMember> = MemberEdges.sorted(members, kept, compare);
		final places: Array<Int> = members.map(m -> m.index);
		if (writable(reached)) for (place => m in reached) places[m.index] = place;
		return places;
	}

}
