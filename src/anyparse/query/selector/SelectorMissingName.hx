package anyparse.query.selector;

/**
 * Captures the trimmed colon segment for the missing name diagnostic.
 */
@:re('[ \\t\\r\\n]*([^:> \\t\\r\\n][^:>]*:)[ \\t\\r\\n]*(?=>|$)') @:captureGroup(1) @:rawString
abstract SelectorMissingName(String) from String to String {}
