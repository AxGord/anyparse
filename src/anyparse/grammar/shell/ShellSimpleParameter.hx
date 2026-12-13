package anyparse.grammar.shell;

/**
 * An unbraced name consumes its identifier, while positional and special parameters consume a single character.
 */
@:re("\\$(?:[A-Za-z_][A-Za-z_0-9]*|[0-9@*#?$!-])") @:rawString abstract ShellSimpleParameter(String) from String to String {}
