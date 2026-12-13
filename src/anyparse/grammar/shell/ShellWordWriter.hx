package anyparse.grammar.shell;

/** Writes a shell word from its parts, including the original spelling of each terminal. */
@:nullSafety(Strict) final class ShellWordWriter {

	public static function write(word: ShellWord): String {
		return part(word.first) + word.rest.map(part).join('');
	}

	private static function part(value: ShellWordPart): String {
		return switch value {
			case Quoted(value): quote(value);
			case Expanded(value): expansion(value);
			case Process(value): process(value);
			case Escaped(text): text;
			case Unquoted(text): text;
		};
	}

	private static function quote(value: ShellQuote): String {
		return switch value {
			case Single(items): "'" + items.join('') + "'";
			case Double(items): '"' + items.map(doublePart).join('') + '"';
			case AnsiC(items): "$'" + items.map(ansiPart).join('') + "'";
		};
	}

	private static function expansion(value: ShellExpansion): String {
		return switch value {
			case Parameter(text): text;
			case BracedParameter(items): "${" + items.map(parameterPart).join('') + '}';
			case Command(items): '$(' + items.map(commandPart).join('') + ')';
			case Arithmetic(items): '$((' + items.map(commandPart).join('') + '))';
			case Backtick(items): '`' + items.map(backtickPart).join('') + '`';
		};
	}

	private static function process(value: ShellProcess): String {
		return switch value {
			case Input(items): '<(' + items.map(commandPart).join('') + ')';
			case Output(items): '>(' + items.map(commandPart).join('') + ')';
		};
	}

	private static function commandPart(value: ShellCommandPart): String {
		return switch value {
			case Parenthesized(items): '(' + items.map(commandPart).join('') + ')';
			case Quoted(value): quote(value);
			case Expanded(value): expansion(value);
			case Process(value): process(value);
			case Escaped(text): text;
			case Text(text): text;
		};
	}

	private static function parameterPart(value: ShellParameterPart): String {
		return switch value {
			case Quoted(value): quote(value);
			case Expanded(value): expansion(value);
			case Process(value): process(value);
			case Escaped(text): text;
			case Text(text): text;
		};
	}

	private static function backtickPart(value: ShellBacktickPart): String {
		return switch value {
			case NestedBacktick(items): '\\`' + items.map(backtickPart).join('') + '\\`';
			case Quoted(value): quote(value);
			case Expanded(value): expansion(value);
			case Process(value): process(value);
			case Escaped(text): text;
			case Text(text): text;
		};
	}

	private static function doublePart(value: ShellDoublePart): String {
		return switch value {
			case DefaultParameter(value): doubleParameter(value);
			case Expanded(value): expansion(value);
			case Escaped(text): text;
			case Text(text): text;
		};
	}

	private static function doubleParameter(value: ShellDoubleParameter): String {
		return switch value.body {
			case BracedParameter(items): "${" + items.map(doubleParameterPart).join('') + '}';
		};
	}

	private static function doubleParameterPart(value: ShellDoubleParameterPart): String {
		return switch value {
			case DefaultParameter(value): doubleParameter(value);
			case Expanded(value): expansion(value);
			case Double(items): quote(ShellQuote.Double(items));
			case EscapedBrace: '\\}';
			case Escaped(text): text;
			case Text(text): text;
		};
	}

	private static function ansiPart(value: ShellAnsiPart): String {
		return switch value {
			case Escaped(text): text;
			case Text(text): text;
		};
	}

}
