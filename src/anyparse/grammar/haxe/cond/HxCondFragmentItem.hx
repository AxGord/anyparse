package anyparse.grammar.haxe.cond;

import anyparse.grammar.haxe.lit.HxRegexLit;
import anyparse.grammar.haxe.meta.HxMetaName;

/**
 * One piece of a region's raw text that is no switch label. A quote, a brace or a comment that does not close ends the
 * run, since no piece reads its opening byte alone. A metadata tag is one piece, since its name may be a label's word.
 */
@:peg enum HxCondFragmentItem {
	Braces(block: HxCondFragmentBlock);
	DoubleQuoted(text: HxCondFragmentString);
	SingleQuoted(text: HxCondFragmentTemplate);
	BlockComment(text: HxPpCondComment);
	LineComment(text: HxCondFragmentLineComment);
	Regex(text: HxRegexLit);
	Meta(name: HxMetaName);
	Word(text: HxCondFragmentWord);
	Other(text: HxCondFragmentChar);
}
