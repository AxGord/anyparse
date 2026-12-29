package anyparse.check.common.members;

import anyparse.check.common.members.MemberSlots.OrderedMember;
import haxe.Exception;

/** Two members, by source index, that no reorder may let pass each other: `before` stands above `after` and has to stay there. */
typedef MemberEdge = { final before: Int; final after: Int; }

/** The one answer to "what is the canonical order of these members when some pairs of them have to keep their source order". */
@:nullSafety(Strict) final class MemberEdges {

	/**
	 * `members` ordered by `compare` as far as `edges` allow: a linear extension of
	 * the edges that takes the canonically-smallest available member at each step, so a
	 * pinned pair costs only that pair and every member no edge holds still reaches its canonical slot.
	 *
	 * Acyclic BY CONSTRUCTION: every edge runs from a lower source position to a higher one, so the
	 * source order is itself a linear extension and no step can run out of candidates - a step that
	 * does is a broken invariant, not bad input. Idempotent for the reason the edges are
	 * permutation-independent: they are read off the pair's CURRENT relative order, which the result
	 * preserves, and `compare` has to break its last tie on source position.
	 */
	public static function sorted(
		members: Array<OrderedMember>, edges: Array<MemberEdge>, compare: (OrderedMember, OrderedMember) -> Int
	): Array<OrderedMember> {
		final indegree: Array<Int> = [ for (_ in members) 0 ];
		for (edge in edges) indegree[edge.after]++;
		final taken: Array<Bool> = [ for (_ in members) false ];
		final out: Array<OrderedMember> = [];
		while (out.length < members.length) {
			var best: Int = -1;
			for (i => m in members) if (!taken[i] && indegree[i] == 0 && (best < 0 || compare(m, members[best]) < 0)) best = i;
			if (best < 0)
				throw new Exception(
					'member-order: the kept pairs hold a cycle, which edges from a lower to a higher source position cannot form'
				);
			taken[best] = true;
			out.push(members[best]);
			for (edge in edges) if (edge.before == best) indegree[edge.after]--;
		}
		return out;
	}

}
