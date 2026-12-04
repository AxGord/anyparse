package unit.macro;

import anyparse.grammar.haxe.lit.HxIdentLit;

/**
 * Heads and followers in one enum: `_` is a wildcard only before `:`, `,` or the keyword `if`, and
 * `rest` a keyword only before `:`; before anything else either word falls through to `Named`.
 */
@:peg
@:schema(anyparse.grammar.haxe.HaxeFormat)
@:ws
enum FollowedByType {

	@:lit('_')
	@:followedBy(':', ',', 'if')
	Wildcard;

	@:kw('rest')
	@:followedBy(':')
	Rest;

	@:lit(':')
	Colon;

	@:lit(',')
	Comma;

	@:kw('if')
	If;

	@:lit('=')
	Assign;

	Named(name: HxIdentLit);

}
