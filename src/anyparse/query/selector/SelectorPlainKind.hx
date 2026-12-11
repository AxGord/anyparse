package anyparse.query.selector;

/**
 * Captures the initial word of a segment without a colon.
 */
@:re('[ \\t\\r\\n]*([^:> \\t\\r\\n]+)[ \\t\\r\\n]*') @:captureGroup(1) @:rawString
abstract SelectorPlainKind(String) from String to String {}
