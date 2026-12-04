package unit.macro;

/** The span-bearing parser of `FollowedByWrap`: a head's span ends where its lookahead left the position. */
@:build(anyparse.macro.Build.buildParser(unit.macro.FollowedByWrap, { spans: true }))
@:nullSafety(Strict)
class FollowedBySpanParser {}

/** The generated parser of `FollowedByWrap`. */
@:build(anyparse.macro.Build.buildParser(unit.macro.FollowedByWrap))
@:nullSafety(Strict)
class FollowedByParser {}
