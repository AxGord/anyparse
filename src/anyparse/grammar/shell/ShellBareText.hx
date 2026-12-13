package anyparse.grammar.shell;

/**
 * Unquoted text stops at a command separator or a token that starts another word part.
 */
@:re("(?:[^ \\t\\r\\n|&;()<>\"'`\\\\$]|\\$(?![A-Za-z0-9_@*#?$!{'(-]))+") @:rawString abstract ShellBareText(String)
	from String to String {}
