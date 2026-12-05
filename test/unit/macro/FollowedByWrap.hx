package unit.macro;

/** A head and the token after it: the head's lookahead peeks the follower, the tail consumes it. */
@:peg @:schema(anyparse.grammar.haxe.HaxeFormat) @:ws typedef FollowedByWrap = { var head: FollowedByType; var tail: FollowedByType; };
