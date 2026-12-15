package anyparse.grammar.shell;

import anyparse.grammar.shell.ShellIfTail;

/** The one answer to "how are shell if, elif and else command lists grouped". */
typedef ShellIf = {

	final keyword: ShellIfKeyword;
	final branch: ShellIfBranch;

	@:tryparse
	final elifs: Array<ShellElif>;

	final tail: ShellIfTail;

}
