package anyparse.grammar.shell;

/**
 * The optional opening parenthesis. Bare esac without it closes the case command.
 */
@:re('\\(|(?!' + anyparse.grammar.shell.ShellEsacKeyword + ')') @:rawString abstract ShellCasePatternStart(String) from String to String {}
