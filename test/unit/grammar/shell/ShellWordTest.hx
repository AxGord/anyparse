package unit.grammar.shell;

import anyparse.grammar.shell.ShellQueryPlugin;
import anyparse.grammar.shell.ShellWord;
import anyparse.grammar.shell.ShellWordQueryWalker;
import anyparse.grammar.shell.ShellWordRecovery;
import anyparse.query.QueryNode;
import anyparse.runtime.Span;

@:nullSafety(Strict) final class ShellWordTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-SEPARATES-WORD-PARTS')
	public function testWriterPreservesEveryWordPartAndItsSpelling(): Void {
		final words: Array<String> = [
			"prefix'  literal $x \\  '\"${name:-$(printf '%s' \"$x\")} suffix\"$'\\n\\x41'",
			"\\ \\$\\\n$USER$9$?$-$${10}${v//\\//_}",
			"$((1 + (2 * $(n))))",
			"start<(cat \"$(file)\")>(cat >out)end",
			"`printf '%s' \\`echo\\``",
			"\"\\q \\$ \\\" \\\\ \\\n $'literal' <(literal)\"",
			'\"line  \r\n\tlast \"',
			"$(  (echo 'a)')\n  printf \\)  )",
			"'雪🙂'\"été\"",
			"''\"\"$''"
		];
		for (word in words) {
			final parsed: ShellWord = ShellWordParser.parse(word);
			final written: String = ShellWordWriter.write(parsed, ShellWordFormat.WRITE_OPTIONS);
			Assert.equals(word, written);
			Assert.same(parsed, ShellWordParser.parse(written));
			Assert.equals(0, ShellWordRecovery.read(word).errors.length);
		}
	}

	@:pin('control')
	@:killer('M-SHELL-WORD-PROJECTION-DROPS-PARTS')
	public function testNestedExpansionsAreStructuredInsideDoubleQuotes(): Void {
		final source: String = "\"before${x:-$(echo \"$y\")}after\"";
		final parsed: ShellWord = ShellWordParser.parse(source);
		switch parsed.first {
			case Quoted(Double([
				Text(before),
				DefaultParameter({
					body: BracedParameter([
						Text(parameterText),
						Expanded(Command([Text(command), Quoted(Double([Expanded(Parameter(name))]))]))
					])
				}),
				Text(after)
			])):
				Assert.equals('before', (before: String));
				Assert.equals('x:-', (parameterText: String));
				Assert.equals('echo ', (command: String));
				Assert.equals("$y", (name: String));
				Assert.equals('after', (after: String));
			case _:
				Assert.fail('expected a double-quoted word with nested parameter and command expansions');
		}
		Assert.equals(0, parsed.rest.length);
		final plugin: ShellQueryPlugin = new ShellQueryPlugin();
		final tree: QueryNode = plugin.parseFile(source);
		Assert.equals(source.length, tree.span?.to);
		Assert.isTrue(tree.children.length > 0);
		final kinds: Array<String> = plugin.projectedKinds();
		Assert.isTrue(kinds.contains(tree.kind));
		for (part in tree.children) Assert.isTrue(kinds.contains(part.kind));
		Assert.equals(source, plugin.writeRoundTrip(source));
		Assert.equals(source, plugin.writeRoundTripPlain(source));
	}

	@:pin('control')
	@:killer('M-SHELL-DOUBLE-DEFAULT-USES-UNQUOTED-RULES')
	public function testDoubleQuotedDefaultRetainsTheApostrophe(): Void {
		final source: String = "\"${x:-it's fine}\"";
		final parsed: ShellWord = ShellWordParser.parse(source);
		switch parsed.first {
			case Quoted(Double([DefaultParameter({ body: BracedParameter([Text(operand)]) })])):
				Assert.equals("x:-it's fine", (operand: String));
			case _:
				Assert.fail('expected a literal apostrophe in the default operand');
		}
		Assert.equals(source, ShellWordWriter.write(parsed, ShellWordFormat.WRITE_OPTIONS));
		Assert.equals(0, ShellWordRecovery.read(source).errors.length);

		final unfinished: String = "\"${x:-it's fine}";
		final recovered = ShellWordRecovery.read(unfinished); // noqa: explicit-local-type
		Assert.equals(0, recovered.span.from);
		Assert.equals(unfinished.length, recovered.span.to);
		Assert.same(['"'], recovered.errors.map(error -> error.expected));
		Assert.equals(unfinished.length, recovered.errors[0].span.from);
		Assert.equals(unfinished.length, recovered.errors[0].span.to);

		final parts: Array<QueryNode> = ShellWordQueryWalker.walk(unfinished, false);
		final doubleQuote: QueryNode = parts[0].children[0];
		Assert.equals('Double', doubleQuote.kind);
		Assert.equals(0, doubleQuote.span?.from);
		Assert.equals(unfinished.length, doubleQuote.span?.to);
		Assert.equals(unfinished.length, doubleQuote.children[0].span?.to);
	}

	@:pin('control')
	@:killer('M-SHELL-ESCAPED-BACKTICK-LOSES-NESTING')
	public function testEscapedBackticksDelimitAnInnerCommand(): Void {
		final source: String = '`echo \\`printf x\\``';
		final parsed: ShellWord = ShellWordParser.parse(source);
		switch parsed.first {
			case Expanded(Backtick([Text(outer), NestedBacktick([Text(inner)])])):
				Assert.equals('echo ', (outer: String));
				Assert.equals('printf x', (inner: String));
			case _:
				Assert.fail('expected a command substitution inside the outer backticks');
		}
		Assert.equals(source, ShellWordWriter.write(parsed, ShellWordFormat.WRITE_OPTIONS));
		Assert.equals(0, ShellWordRecovery.read(source).errors.length);

		final parts: Array<QueryNode> = ShellWordQueryWalker.walk(source, false);
		final outer: QueryNode = parts[0].children[0];
		final inner: QueryNode = outer.children[1];
		Assert.equals('NestedBacktick', inner.kind);
		Assert.equals(6, inner.span?.from);
		Assert.equals(18, inner.span?.to);
		Assert.equals(8, inner.children[0].span?.from);
		Assert.equals(16, inner.children[0].span?.to);
	}

	@:pin('control')
	@:killer('M-SHELL-WORD-EOF-RECOVERY-OFF')
	public function testTolerantParserKeepsTheSpanAndReportsTheMissingCloser(): Void {
		final cases: Array<{ source: String, expected: String }> = [
			{ source: "plain'open", expected: "'" },
			{ source: 'pre\"open', expected: '\"' },
			{ source: "$'unclosed", expected: "'" },
			{ source: "${x:-hello", expected: '}' },
			{ source: "$(echo x", expected: ')' },
			{ source: '`echo x', expected: '`' },
			{ source: "$((1 + 2", expected: '))' },
			{ source: "$((1 + 2)", expected: '))' },
			{ source: '<(echo x', expected: ')' },
			{ source: '>(echo x', expected: ')' },
			{ source: "$'unfinished\\", expected: "'" },
			{ source: "$(unfinished\\", expected: ')' },
			{ source: "${x:-unfinished\\", expected: '}' }
		];
		for (sample in cases) {
			final result: { final span: Span; final errors: Array<ParseError>; } = ShellWordRecovery.read(sample.source);
			Assert.equals(0, result.span.from);
			Assert.equals(sample.source.length, result.span.to);
			Assert.equals(1, result.errors.length);
			final error: ParseError = result.errors[0];
			Assert.equals(sample.expected, error.expected);
			Assert.equals(sample.source, error.source);
			Assert.equals(sample.source.length, error.span.from);
			Assert.equals(sample.source.length, error.span.to);
			Assert.raises(ShellWordParser.parse.bind(sample.source), ParseError);
		}
		final nested: String = "\"$(echo ${v:-x";
		final result: { final span: Span; final errors: Array<ParseError>; } = ShellWordRecovery.read(nested);
		Assert.equals(nested.length, result.span.to);
		Assert.same(['}', ')', '"'], result.errors.map(error -> error.expected));
	}

	@:pin('control')
	@:killer('M-SHELL-WORD-TRAILING-INPUT')
	public function testWordStopsAtUnquotedCommandSeparators(): Void {
		Assert.equals('one', ShellWordWriter.write(ShellWordParser.parse('one'), ShellWordFormat.WRITE_OPTIONS));
		for (source in ['', ' one', 'one ', 'one two', 'one|two', 'one>two', 'one;two'])
			Assert.raises(ShellWordParser.parse.bind(source), ParseError);
	}

}
