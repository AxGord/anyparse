package anyparse.grammar.shell;

/**
 * A case arm uses an explicit operator or ends at the closing keyword of the case command.
 */
enum ShellCaseArmEnd {
	Terminated(termination: ShellCaseTermination);
	Final(boundary: ShellCaseCloseBoundary);
}
