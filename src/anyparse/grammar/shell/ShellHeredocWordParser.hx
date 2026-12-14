package anyparse.grammar.shell;

import anyparse.runtime.Input;
import anyparse.runtime.ParseError;
import anyparse.runtime.Parser;

/** The one answer to "where does the generated shell command word end within a heredoc declaration". */
#if !macro
@:build(anyparse.macro.Build.buildParser(anyparse.grammar.shell.ShellCommandWord))
@:build(anyparse.grammar.shell.ShellHeredocWordParser.addExtentEntry())
#end
@:nullSafety(Strict) final class ShellHeredocWordParser {

	#if macro
	public static function addExtentEntry(): Array<haxe.macro.Expr.Field> {
		final entry: haxe.macro.Expr.TypeDefinition = macro class {
			public static function endAt(input: Input, at: Int): Int {
				final context: Parser = new Parser(input);
				context.pos = at;
				try {
					parseShellCommandWord(context);
					return context.pos;
				} catch (_: ParseError) {
					return -1;
				}
			}
		};
		return haxe.macro.Context.getBuildFields().concat(entry.fields);
	}
	#end

}
