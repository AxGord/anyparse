package anyparse.grammar.haxe.cond;

/** A run of a single-quoted string's own text: no dollar, no closing quote, an escape read with its character. */
@:re("(?:[^'\\\\$]|\\\\[\\s\\S])+") abstract HxCondFragmentTemplateText(String) from String to String {}
