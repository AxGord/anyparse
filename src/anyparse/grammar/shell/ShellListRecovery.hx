package anyparse.grammar.shell;

import anyparse.runtime.Node;
import anyparse.runtime.Parser;
import anyparse.runtime.StringInput;

/** The one answer to "what list and diagnostics did the tolerant shell grammar find". */
@:nullSafety(Strict) final class ShellListRecovery {

	public static function read(source: String) { // noqa: explicit-type
		final ctx: Parser = new Parser(new StringInput(source));
		final value = ShellListSpanParser.parseWith(ctx); // noqa: explicit-local-type
		for (error in ctx.errors) error.source = source;
		return new Node(value, value._span, ctx.errors, 0);
	}

}
