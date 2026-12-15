package anyparse.grammar.shell;

/**
 * A for command chooses word iteration or an arithmetic header.
 */
enum ShellForForm {
	Arithmetic(loop: ShellArithmeticFor);
	Words(loop: ShellWordLoop);
}
