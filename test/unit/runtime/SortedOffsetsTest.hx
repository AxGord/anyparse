package unit.runtime;

import anyparse.runtime.SortedOffsets;

/** `SortedOffsets.firstIn`: the smallest offset inside a half-open range, both bounds honoured. */
@:nullSafety(Strict) final class SortedOffsetsTest extends Test {

	private static final OFFSETS: Array<Int> = [3, 10, 17, 40];

	@:pin('control')
	@:killer('M-SORTED-OFFSETS-LOWER-BLIND')
	public function testAnOffsetBelowTheRangeIsNotInIt(): Void {
		Assert.equals(10, SortedOffsets.firstIn(OFFSETS, 4, 20));
		Assert.equals(17, SortedOffsets.firstIn(OFFSETS, 11, 20));
	}

	@:pin('control')
	@:killer('M-SORTED-OFFSETS-UPPER-BLIND')
	public function testTheUpperBoundIsExclusive(): Void {
		Assert.equals(-1, SortedOffsets.firstIn(OFFSETS, 11, 17));
		Assert.equals(-1, SortedOffsets.firstIn(OFFSETS, 41, 50));
	}

	/** M-SORTED-OFFSETS-UPPER-BLIND drops only the upper bound; every expected offset here lies below it, so it stays green. */
	@:pin('guard') // noqa: guard-pin-arm-reach
	@:killer('M-SORTED-OFFSETS-LOWER-BLIND')
	public function testTheLowerBoundIsInclusive(): Void {
		Assert.equals(3, SortedOffsets.firstIn(OFFSETS, 3, 4));
		Assert.equals(40, SortedOffsets.firstIn(OFFSETS, 18, 41));
		Assert.equals(-1, SortedOffsets.firstIn([], 0, 10));
	}

	/** The greatest offset of a range honours the same two bounds. */
	@:pin('control')
	@:killer('M-SORTED-OFFSETS-LAST-LOWER-BLIND', 'M-SORTED-OFFSETS-LAST-UPPER-INCLUDED')
	public function testTheLastOffsetOfARangeKeepsItsBounds(): Void {
		Assert.equals(10, SortedOffsets.lastIn(OFFSETS, 4, 17));
		Assert.equals(17, SortedOffsets.lastIn(OFFSETS, 17, 18));
		Assert.equals(-1, SortedOffsets.lastIn(OFFSETS, 18, 40));
		Assert.equals(-1, SortedOffsets.lastIn(OFFSETS, 0, 3));
		Assert.equals(-1, SortedOffsets.lastIn([], 0, 10));
	}

}
