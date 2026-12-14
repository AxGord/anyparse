package anyparse.grammar.shell;

/** A less-than followed by an open parenthesis belongs to a process substitution. */
@:re('(?:&(?:\\\\\\r?\\n)*>(?:(?:\\\\\\r?\\n)*>)?|>(?:(?:\\\\\\r?\\n)*[>|&]|(?!(?:\\\\\\r?\\n)*\\())|<(?:(?:\\\\\\r?\\n)*<(?:\\\\\\r?\\n)*<|(?:\\\\\\r?\\n)*[>&]|(?!(?:\\\\\\r?\\n)*[<(])))')
@:rawString abstract ShellRedirectOperator(String) from String to String {}
