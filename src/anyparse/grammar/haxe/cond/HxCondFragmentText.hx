package anyparse.grammar.haxe.cond;

import anyparse.grammar.haxe.lit.HxRegexLit;
import anyparse.grammar.haxe.meta.HxMetaName;

/**
 * One piece of a region's raw text that is a single token to the lexer and may spell a word, a quote or a brace of its own:
 * a string, a comment, a regex, or a metadata tag, whose name may be a keyword. Every reader of raw region text tries it
 * before a word.
 */
@:peg enum HxCondFragmentText {
	DoubleQuoted(text: HxCondFragmentString);
	SingleQuoted(text: HxCondFragmentTemplate);
	BlockComment(text: HxPpCondComment);
	LineComment(text: HxCondFragmentLineComment);
	Regex(text: HxRegexLit);
	Meta(name: HxMetaName);
}
