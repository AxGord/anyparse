package anyparse.grammar.shell;

/** A lookahead for a reserved word that can end a control list. The enclosing clause consumes it. */
@:re("(?=(?:t(?:\\\\\\r?\\n)*h(?:\\\\\\r?\\n)*e(?:\\\\\\r?\\n)*n|e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*i(?:\\\\\\r?\\n)*f|e(?:\\\\\\r?\\n)*l(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*e|f(?:\\\\\\r?\\n)*i|d(?:\\\\\\r?\\n)*o|d(?:\\\\\\r?\\n)*o(?:\\\\\\r?\\n)*n(?:\\\\\\r?\\n)*e|e(?:\\\\\\r?\\n)*s(?:\\\\\\r?\\n)*a(?:\\\\\\r?\\n)*c)(?:\\\\\\r?\\n)*(?:[ \\t\\r\\n;|&()]|[<>](?!\\()|$))")
@:rawString abstract ShellControlKeyword(String) from String to String {}
