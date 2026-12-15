package anyparse.grammar.shell;

import anyparse.runtime.DeferredBodies.DeferredBody;
import anyparse.runtime.DeferredBodies.DeferredDelimiter;

using StringTools;

/** The one answer to "how does a shell heredoc declaration determine its delimiter and body policy". */
@:nullSafety(Strict) final class ShellHeredocDelimiter {

	public final delimiter: DeferredDelimiter;
	public final literal: Bool;

	private function new(delimiter: DeferredDelimiter, literal: Bool) {
		this.delimiter = delimiter;
		this.literal = literal;
	}

	public function bodyText(lineBreak: ShellLineBreak, body: DeferredBody): String {
		final raw: String = lineBreak.raw.substring(body.body.from - lineBreak.span.from, body.body.to - lineBreak.span.from);
		final indentPattern: Null<String> = delimiter.indentPattern;
		if (indentPattern == null) return raw;
		final continuation: Null<String> = delimiter.continuationPattern;
		if (continuation == null) return new EReg('(^|\\n)$indentPattern', 'g').replace(raw, '$1');

		final indent: EReg = new EReg('^$indentPattern', '');
		final fragments: EReg = new EReg('$continuation|[^\\n]*\\n|[^\\n]+$', 'g');
		var atRecordStart: Bool = true;
		return fragments.map(raw, fragment -> {
			final spelling: String = fragment.matched(0);
			final continued: Null<String> = fragment.matched(1);
			final stripped: String = atRecordStart ? indent.replace(spelling, '') : spelling;
			// A tab-only continuation contributes no content before the next fragment.
			atRecordStart = continued == null || (atRecordStart && indent.replace(continued, '') == '');
			return stripped;
		});
	}

	public static macro function project(open: haxe.macro.Expr): haxe.macro.Expr {
		return macro anyparse.grammar.shell.ShellHeredocDelimiter.read($e{open}.token, $e{open}.target).delimiter;
	}

	#if !macro
	public static function read(token: ShellHeredocOperator, spelling: ShellHeredocWord): ShellHeredocDelimiter {
		final word: ShellListWord = ShellHeredocWordParser.parse(spelling).word;
		final text: StringBuf = new StringBuf();
		var literal: Bool = false;
		for (part in [word.first].concat(word.rest)) switch part {
			case ContinuedLine:
			case Incomplete(_):
				throw anyparse.runtime.ParseError.backtrack;
			case Part(Quoted(quote)):
				literal = true;
				text.add(unquote(quote));
			case Part(Escaped(escape)):
				final value: String = (escape: String).substr(1);
				if (value != '\n') {
					literal = true;
					text.add(value);
				}
			case Part(value):
				text.add(ShellWordWriter.writeShellWordPartNode(value, ShellWordFormat.WRITE_OPTIONS));
		}

		final tokenText: String = token;
		final indentPattern: Null<String> = tokenText.endsWith('-') ? '\\t+' : null;
		final continuationPattern: Null<String> = literal ? null : ShellLineBreak.CONTINUED_RECORD;
		return new ShellHeredocDelimiter(
			{ text: text.toString(), indentPattern: indentPattern, continuationPattern: continuationPattern }, literal
		);
	}

	private static function unquote(quote: ShellQuote): String {
		return switch quote {
			case Single(items): items.join('');
			case Double(items): items.map(item -> switch item {
				case Escaped(text):
					final value: String = (text: String).substr(1);
					value == '\n' || value == '\r\n' ? '' : value;
				case _: ShellWordWriter.writeShellDoublePartNode(item, ShellWordFormat.WRITE_OPTIONS);
			}).join('');
			case AnsiC(items): ShellAnsiEscape.decodeParts(items);
		};
	}
	#end

}
