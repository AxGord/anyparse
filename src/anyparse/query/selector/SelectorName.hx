package anyparse.query.selector;

/**
 * Captures an unquoted name with its surrounding selector whitespace removed.
 */
@:re('[ \\t\\r\\n]*([^> \\t\\r\\n](?:[^>]*[^> \\t\\r\\n])?)[ \\t\\r\\n]*') @:captureGroup(1) @:rawString
abstract SelectorName(String) from String to String {}
