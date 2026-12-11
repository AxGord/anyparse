package anyparse.query.selector;

/**
 * Consumes the remainder for an unterminated quoted name, including later path separators.
 */
@:re('[\\s\\S]*') @:rawString abstract SelectorRemainder(String) from String {}
