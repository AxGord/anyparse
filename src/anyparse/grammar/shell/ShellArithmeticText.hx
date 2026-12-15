package anyparse.grammar.shell;

/**
 * Raw arithmetic text outside nested or quoted syntax, stopping before a clause separator.
 */
@:re("(?:[^;()\"'`\\\\$]|\\$(?![A-Za-z0-9_@*#?$!{'(-]))+") @:rawString abstract ShellArithmeticText(String) from String to String {}
