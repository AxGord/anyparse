package anyparse.format.wrap;

/**
 * How a ternary whose two branches are both multi-line blocks or object literals joins them, the verdict
 * `BinaryChainEmit.emit` takes as `blockBranches`. `Off` leaves the cascade's shape (`?` and `:` each opening a
 * line); `Close` puts the `:` and the else branch's opener on the then branch's closing line (`} : {`); `Full`
 * also keeps `cond ? {` on the condition's line while that line fits, as `if (c) { } else { }` does, and falls
 * back to `Close` when it does not.
 */
enum abstract TernaryBlockBranches(Int) {
	final Off = 0;
	final Close = 1;
	final Full = 2;
}
