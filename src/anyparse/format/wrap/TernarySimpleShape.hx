package anyparse.format.wrap;

/**
 * The fewer-lines shape a ternary with plain operands may take once it breaks, the verdict `BinaryChainEmit.emit` takes
 * as `simpleShape`. `Off` leaves the cascade's shape (`?` and `:` each opening a line); `OneLine` keeps `? a : b` on one
 * continuation line when it fits; `Head` keeps `cond ? a : ` and the head of a multi-line else branch on the
 * condition's line when that line fits and ends at the branch's opener, else `cond ? a` there and `: else` below it.
 */
enum abstract TernarySimpleShape(Int) {
	final Off = 0;
	final OneLine = 1;
	final Head = 2;
}
