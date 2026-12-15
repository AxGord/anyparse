package anyparse.grammar.shell;

/**
 * The source spelling of the case operator for stopping, falling through or retesting.
 */
@:re(';(?:\\\\\\r?\\n)*(?:;(?:\\\\\\r?\\n)*&|;|&)') @:rawString abstract ShellCaseTerminator(String) from String to String {}
