package anyparse.grammar.haxe.format;

/**
 * Closed set of values `sameLine.ternaryBlockBranches` accepts, mapped by `HaxeFormatConfigLoader` onto
 * `HxModuleWriteOptions.ternaryBlockBranches`: `none` (the default) keeps the broken ternary, `close` writes the
 * branch seam as `} : {`, `full` also keeps `cond ? {` on the condition's line while it fits.
 */
enum abstract HxFormatTernaryBlockBranchesPolicy(String) to String {
	final None = 'none';
	final Close = 'close';
	final Full = 'full';
}
