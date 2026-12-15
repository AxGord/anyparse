package unit.grammar.shell;

import anyparse.grammar.shell.ShellDoublePart;

@:nullSafety(Strict) final class ShellWriterEntryTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-BREAKS-DELIMITED-PARTS')
	public function testRendersDoubleQuotedPartWithoutOuterQuotes(): Void {
		final spellings: Array<String> = ["${value:-fallback}", "$(printf '%s' \"$value\")"];
		for (spelling in spellings) {
			final part: ShellDoublePart = switch ShellWordParser.parse('"$spelling"').first {
				case Quoted(Double([value])): value;
				case _: throw 'expected a double-quoted word with one part';
			};
			Assert.equals(spelling, ShellWordWriter.writeShellDoublePartNode(part, ShellWordFormat.WRITE_OPTIONS));
		}
	}

}
