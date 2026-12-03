package anyparse.format.wrap;

/**
 * The fewer-lines shapes a ternary with plain operands may take once it breaks, the verdict `BinaryChainEmit.emit` takes
 * as `simpleShape`: two flags, each its own test of the operands, so one ternary may hold both. `joinsBranches` keeps
 * `? a : b` on one continuation line when both branches render flat and that line fits; `keepsHead` keeps `cond ? a : `
 * and the head of a multi-line else branch on the condition's line when that line fits and ends at the branch's opener,
 * else `cond ? a` there and `: else` below it. Holding both, the joined line gives way to the head once the else breaks.
 */
enum abstract TernarySimpleShape(Int) {

	final Off = 0;
	final OneLine = 1;
	final Head = 2;
	final OneLineElseHead = 3;

	/** True iff `? a : b` may join on one continuation line. */
	public inline function joinsBranches(): Bool {
		return abstract == OneLine || abstract == OneLineElseHead;
	}

	/** True iff the head may stay on the line a multi-line else branch opens. */
	public inline function keepsHead(): Bool {
		return abstract == Head || abstract == OneLineElseHead;
	}

	/** The verdict of the two tests: `oneLine` that the branches may join, `head` that the head may stay on its line. */
	public static function of(oneLine: Bool, head: Bool): TernarySimpleShape {
		if (oneLine) return head ? OneLineElseHead : OneLine;
		return head ? Head : Off;
	}

}
