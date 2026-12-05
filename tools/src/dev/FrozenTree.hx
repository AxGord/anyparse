package dev;

/**
 * A tree no slice may write, its digest at the baseline and the number of files its commit holds (absent from a record made
 * before the count was kept).
 */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef FrozenTree = {

	var dir: String;
	var digest: String;

	@:optional
	var files: Int;

}
