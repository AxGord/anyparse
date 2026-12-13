package anyparse.grammar.shell;

import anyparse.runtime.Node;
import anyparse.runtime.Parser;
import anyparse.runtime.StringInput;

/** The one answer to "what word and missing delimiters did the spanned shell parser find". */
@:nullSafety(Strict) final class ShellWordRecovery {

	/** The generated span type becomes available when the parser call is typed. */
	public static function read(source: String) { // noqa: explicit-type
		final ctx: Parser = new Parser(new StringInput(source));
		final value = ShellWordSpanParser.parseWith(ctx); // noqa: explicit-local-type
		for (error in ctx.errors) error.source = source;
		return new Node(value, value._span, ctx.errors, 0);
	}

}
