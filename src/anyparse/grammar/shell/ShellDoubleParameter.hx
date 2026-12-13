package anyparse.grammar.shell;

/** A parameter value operand inherits double quoting from the enclosing word. */
typedef ShellDoubleParameter = { final start: ShellDoubleParameterStart; final body: ShellDoubleParameterBody; }
