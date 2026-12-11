package anyparse.query.selector;

/**
 * Consumes only selector whitespace before a path separator or the end of input.
 */
@:re('[ \\t\\r\\n]*(?=>|(?![\\s\\S]))') @:rawString abstract SelectorBoundary(String) from String {}
