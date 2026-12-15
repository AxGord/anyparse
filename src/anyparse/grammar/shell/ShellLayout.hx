package anyparse.grammar.shell;

/** A run of shell layout where unescaped newlines and comments are allowed. */
@:re('(?:[ \\t]+|\\r(?!\\n)|\\\\\\r?\\n|#[^\\n]*|\\r?\\n)*') @:rawString abstract ShellLayout(String) from String to String {}
