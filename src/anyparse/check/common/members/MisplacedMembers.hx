package anyparse.check.common.members;

import anyparse.check.common.members.MemberSlots.OrderedMember;
import anyparse.ds.InOrder;

/** A member standing in the wrong place, and the member of the same type it stands on the wrong side of. */
typedef MisplacedMember = { final member: OrderedMember; final rival: OrderedMember; }

/**
 * The one answer to "which of the asked members of an out-of-order type stand in the wrong place themselves": a member next
 * to a misplaced one is not at fault for it.
 *
 * The members NOT asked about are weighed as blocks of neighbours (`trusted`), and an asked member is misplaced when it
 * contradicts the blocks that stand right, or those the remaining asked members form with them. So an old offender outside
 * the window never blames a well-placed new member, and an asked one is found wherever it hides: behind any number of
 * misplaced members of its own rank, or above the member it should follow.
 */
@:nullSafety(Strict) final class MisplacedMembers {

	/**
	 * The misplaced members of `members` whose span `asked` accepts, in source order. `canonical` is the same members sorted,
	 * `flipped` answers whether two members, the lower one first, stand in an order the rule reports, and `section` numbers the
	 * part of the type a member belongs to, in canonical order.
	 */
	public static function among(
		members: Array<OrderedMember>, canonical: Array<OrderedMember>, asked: (Span) -> Bool,
		flipped: (OrderedMember, OrderedMember) -> Bool, section: (OrderedMember) -> Int
	): Array<MisplacedMember> {
		final seat: Array<Int> = [ for (_ in members) 0 ];
		for (i => m in canonical) seat[m.index] = i;
		final contradicts: (OrderedMember, OrderedMember) -> Bool = (a, b) -> a.index > b.index ? flipped(a, b) : flipped(b, a);
		final questioned: Array<OrderedMember> = members.filter(m -> asked(m.span));
		final standing: Array<OrderedMember> = trusted(members.filter(m -> !questioned.contains(m)), seat, section);
		final fitting: Array<OrderedMember> = questioned.filter(m -> !standing.exists(s -> contradicts(m, s)));
		final settled: Array<OrderedMember> = standing.concat(trusted(fitting, seat, section));
		// a settled member contradicts none of the others, so it finds no rival
		return [ for (m in questioned) {
			final rival: Null<OrderedMember> = nearest(m, settled.filter(s -> contradicts(m, s)));
			if (rival != null) {
				final against: OrderedMember = rival;
				{ member: m, rival: against };
			}
		} ];
	}

	/** The one of `others` fewest members away from `m`, or null when there is none. */
	private static function nearest(m: OrderedMember, others: Array<OrderedMember>): Null<OrderedMember> {
		var best: Null<OrderedMember> = null;
		for (other in others) if (best == null || Math.abs(m.index - other.index) < Math.abs(m.index - best.index)) best = other;
		return best;
	}

	/**
	 * The members of `run` taken to stand right, in the order of `seat`. Blocks of neighbours are weighed, not members, so that a
	 * long misplaced run does not outvote the rest by its size: first the blocks of one section, then those of one rank among
	 * the members left, then single members.
	 */
	private static function trusted(run: Array<OrderedMember>, seat: Array<Int>, section: (OrderedMember) -> Int): Array<OrderedMember> {
		final sections: Array<OrderedMember> = keptBlocks(run, (a, b) -> section(a) == section(b), m -> section(m) * seat.length + m.index);
		final ranks: Array<OrderedMember> = keptBlocks(sections, (a, b) -> a.rank == b.rank, m -> seat[m.index]);
		return keptBlocks(ranks, (_, _) -> false, m -> seat[m.index]);
	}

	/**
	 * The members of `run` whose block keeps its place when the blocks are ordered by the `place` of their first members; of two
	 * equally long choices the upper one. A block is a run of neighbours that are pairwise `kin`.
	 */
	private static function keptBlocks(
		run: Array<OrderedMember>, kin: (OrderedMember, OrderedMember) -> Bool, place: (OrderedMember) -> Int
	): Array<OrderedMember> {
		final starts: Array<Int> = [ for (i => m in run) if (i == 0 || !kin(run[i - 1], m)) i ];
		final kept: Array<Bool> = InOrder.kept(starts.map(from -> place(run[from])));
		return [ for (i => m in run) if (kept[starts.filter(from -> from <= i).length - 1]) m ];
	}

}
