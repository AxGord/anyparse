package anyparse.grammar.shell;

/** A value operator selects the enclosing double quote's lexical rules for its operand. */
@:re("\\$(?=\\{!?(?:[A-Za-z_][A-Za-z_0-9]*(?:\\[[^\\]\\r\\n]*\\])?|[0-9]+|[@*#?$!-]):?[-=+?])") @:rawString
abstract ShellDoubleParameterStart(String) from String to String {}
