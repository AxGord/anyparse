package anyparse.query;

import anyparse.runtime.Span;

/**
 * A pair of parentheses in a conditional-compilation condition that holds one flag, negated or not, and changes nothing about
 * how the condition reads: `pair` from `(` to `)`, `operand` the text it holds, both as offsets into the condition's text.
 * Blanks and comments may stand between the two.
 */
typedef CondFlagPair = { final pair: Span; final operand: Span; };
