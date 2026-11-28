package anyparse.grammar.haxe.format;

/**
 * Closed set of values `wrapping.ternarySimpleBranches` and `wrapping.ternarySimpleHead` accept, mapped by
 * `HaxeFormatConfigLoader` onto `HxModuleWriteOptions.ternarySimpleBranchesOneLine` and
 * `HxModuleWriteOptions.ternarySimpleHeadOneLine`: `break` (the default) keeps `?` and `:` on lines of their own,
 * `oneLine` joins the plain operands' line.
 */
enum abstract HxFormatTernarySimplePolicy(String) to String {
	final Break = 'break';
	final OneLine = 'oneLine';
}
