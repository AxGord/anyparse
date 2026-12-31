package anyparse.grammar.haxe.cond;

/**
 * Marker class for the macro-generated SPAN-mode parser of `HxCondValue`: `HxCondValueParser`'s reading, with every ctor of
 * the paired `HxCondValueS` in `anyparse.grammar.haxe.cond.spans.Pairs` carrying the span it was read from.
 */
@:build(anyparse.macro.Build.buildParser(anyparse.grammar.haxe.cond.HxCondValue, { spans: true }))
@:nullSafety(Strict) final class HxCondValueSpanParser {}
