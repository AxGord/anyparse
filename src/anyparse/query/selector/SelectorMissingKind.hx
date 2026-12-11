package anyparse.query.selector;

/**
 * Captures the trimmed colon segment for the missing kind diagnostic.
 */
@:re('[ \\t\\r\\n]*(:(?:[^>]*[^> \\t\\r\\n])?)[ \\t\\r\\n]*(?=>|$)') @:captureGroup(1) @:rawString
abstract SelectorMissingKind(String) from String to String {}
