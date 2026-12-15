package anyparse.grammar.shell;

/** The one answer to "how does a shell case attach alternatives and termination to each arm". */
typedef ShellCase = {

	final keyword: ShellCaseKeyword;
	final afterKeyword: ShellHorizontal;
	final subject: ShellCommandWord;
	final beforeIn: ShellCommandLayout;
	final inKeyword: ShellInKeyword;
	final leading: ShellCommandLayout;

	@:tryparse
	final arms: Array<ShellCaseArm>;

	final close: ShellEsacKeyword;

}
