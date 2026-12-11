package anyparse.query.selector;

/**
 * Captures a kind immediately followed by the quoted name opener.
 */
@:re('[ \\t\\r\\n]*([^:=> \\t\\r\\n]+)="') @:captureGroup(1) @:rawString abstract SelectorQuotedKind(String) from String to String {}
