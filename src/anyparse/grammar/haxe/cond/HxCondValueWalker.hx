package anyparse.grammar.haxe.cond;

/**
 * Marker class for the macro-generated query walker of `HxCondValue`: a preprocessor condition read by
 * `HxCondValueSpanParser` and projected onto `QueryNode`s, every kind the grammar's own ctor name.
 */
@:build(anyparse.macro.Build.buildQueryWalker(anyparse.grammar.haxe.cond.HxCondValue, anyparse.grammar.haxe.cond.HxCondValueSpanParser))
@:nullSafety(Strict) final class HxCondValueWalker {}
