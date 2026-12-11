package anyparse.query.selector;

/**
 * Captures the raw quoted name, stopping at an unescaped closing quote on the same line.
 */
@:re('([^"\\\\\\r\\n]*(?:\\\\[^\\r\\n][^"\\\\\\r\\n]*)*)"') @:captureGroup(1) @:rawString
abstract SelectorQuotedValue(String) from String to String {}
