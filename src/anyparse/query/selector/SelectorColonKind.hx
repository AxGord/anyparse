package anyparse.query.selector;

/**
 * Captures the trimmed kind and consumes the first colon of an unquoted segment.
 */
@:re('[ \\t\\r\\n]*([^:> \\t\\r\\n](?:[^:>]*[^:> \\t\\r\\n])?)[ \\t\\r\\n]*:') @:captureGroup(1) @:rawString
abstract SelectorColonKind(String) from String to String {}
