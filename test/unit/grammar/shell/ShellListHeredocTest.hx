package unit.grammar.shell;

import anyparse.grammar.shell.ShellAnsiEscape;
import anyparse.grammar.shell.ShellHeredoc;
import anyparse.grammar.shell.ShellHeredocDelimiter;

@:nullSafety(Strict) final class ShellListHeredocTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-KEEPS-DELIMITER-QUOTES')
	@:killer('M-SHELL-HEREDOC-LOSES-LITERAL-POLICY')
	@:killer('M-SHELL-GENERATED-WRITER-DROPS-BATCH')
	public function testQuotedDelimiterKeepsLiteralBodyAndSource(): Void {
		final payload: String = "null $HOME \\\r\n雪\n";
		final source: String = 'cat 7<<E\'O\'"F" # header\r\n${payload}EOF\r\nprintf next # tail';
		final list: ShellList = assertRoundTrip(source);
		final open: ShellHeredoc = invocationHeredoc(list);
		final policy: ShellHeredocDelimiter = ShellHeredocDelimiter.read(open.token, open.target);
		Assert.equals('7', open.descriptor);
		Assert.equals('<<', open.token);
		Assert.equals('EOF', policy.delimiter.text);
		Assert.isTrue(policy.literal);
		switch list.body?.rest[0].separator {
			case Newline(lineBreak):
				final body = lineBreak.bodies[0]; // noqa: explicit-local-type
				Assert.equals(payload, policy.bodyText(lineBreak, body));
				Assert.equals(payload, source.substring(body.body.from, body.body.to));
				Assert.equals('EOF\r\n', body.terminator == null ? null : source.substring(body.terminator.from, body.terminator.to));
			case _:
				Assert.fail('expected a newline with a heredoc');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-KEEPS-ANSI-ESCAPES')
	@:killer('M-SHELL-HEREDOC-MASKS-DEL')
	@:killer('M-SHELL-HEREDOC-DECODES-ESCAPE-BYTES-SEPARATELY')
	public function testDelimiterSpellingDistinguishesEscapesAndContinuations(): Void {
		final examples: Array<{ final spelling: String; final text: String; final literal: Bool; }> = [
			{ spelling: 'E\\O\"F\"', text: 'EOF', literal: true },
			{ spelling: 'E\\OF', text: 'EOF', literal: true },
			{ spelling: 'E\\\r\nOF', text: 'EOF', literal: false },
			{ spelling: 'E\\\nOF', text: 'EOF', literal: false },
			{ spelling: '\"E\\\r\nOF\"', text: 'EOF', literal: true },
			{ spelling: '\"E\\\nOF\"', text: 'EOF', literal: true },
			{ spelling: '\"E\\\"F\"', text: 'E\"F', literal: true },
			{ spelling: '\"E\\qF\"', text: 'E\\qF', literal: true },
			{ spelling: "$'\\105\\x4f\\u0046\\U0001F31F'", text: 'EOF🌟', literal: true },
			{ spelling: "$'\\U0010FFFF'", text: '\u{10FFFF}', literal: true },
			{ spelling: "$'\\c?'", text: '\x7f', literal: true },
			{ spelling: "$'\\303\\251'", text: 'é', literal: true },
			{ spelling: "$'\\xC3\\xA9'", text: 'é', literal: true },
			{ spelling: "$'\\xC3\\251/\\360\\x9F\\214\\x9F'", text: 'é/🌟', literal: true },
			{ spelling: "$'\\303\\251\\x21\\360\\x9F\\214\\x9F'", text: 'é!🌟', literal: true },
			{ spelling: "$'\\351\\x7f\\xC3\\xA9'", text: 'é\x7fé', literal: true },
			{ spelling: "$'\\U00110000'", text: '\\U00110000', literal: true },
			{ spelling: "$'\\x'", text: '\\x', literal: true },
			{ spelling: "$HOME", text: "$HOME", literal: false },
			{ spelling: "''", text: '', literal: true }
		];
		for (example in examples) {
			final prefix: String = 'cat <<${example.spelling}\nbody\n';
			final closing: String = '${example.text}\n';
			final next: String = 'printf next\n';
			final source: String = prefix + closing + next;
			final list: ShellList = assertRoundTrip(source);
			switch list.body?.rest[0].separator {
				case Newline(lineBreak):
					final terminator = lineBreak.bodies[0].terminator; // noqa: explicit-local-type
					Assert.equals(prefix.length, terminator?.from);
					Assert.equals(prefix.length + closing.length, terminator?.to);
				case _:
					Assert.fail('expected a newline with a heredoc');
			}
			final open: ShellHeredoc = invocationHeredoc(list);
			final policy: ShellHeredocDelimiter = ShellHeredocDelimiter.read(open.token, open.target);
			Assert.equals(example.text, policy.delimiter.text);
			Assert.equals(example.literal, policy.literal);
		}

		for (delimiter in ["'EOF", '"EOF']) {
			Assert.raises(ShellHeredocDelimiter.read.bind('<<', delimiter), ParseError);
			final declaration: String = 'cat <<$delimiter';
			Assert.raises(ShellListParser.parse.bind(declaration), ParseError);
			Assert.raises(ShellListRecovery.read.bind(declaration), ParseError);
		}

		final escapes: Array<{ final spelling: ShellAnsiEscape; final text: String; }> = [
			{ spelling: '\\c', text: '\\c' },
			{ spelling: '\\cI', text: '\t' },
			{ spelling: '\\c?', text: '\x7f' },
			{ spelling: '\\123', text: 'S' },
			{ spelling: '\\x23', text: '#' },
			{ spelling: '\\uQ', text: '\\uQ' },
			{ spelling: '\\u0000', text: '\x00' }
		];
		for (escape in escapes) Assert.equals(escape.text, escape.spelling.decode());
	}

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-RETAINS-LEADING-TABS')
	public function testPendingBodiesFollowDeclarationOrderAndStripOnlyTabs(): Void {
		final source: String = "2<<FIRST cat {fd}<<- 'SECOND'; printf same # header\n\tfirst\nFIRST\n\t\tsecond\n \tspace\n\tSECOND\nnext";
		final list: ShellList = assertRoundTrip(source);
		switch list.body?.first.first.first {
			case Simple({ command: Prefixed({ first: { item: Heredoc(first) }, invocation: { arguments: [{ item: Heredoc(second) }] } }) }):
				Assert.equals('2', first.descriptor);
				Assert.equals('{fd}', second.descriptor);
				Assert.equals('<<-', second.token);
				Assert.equals(' ', second.beforeTarget);
				switch list.body?.rest[1].separator {
					case Newline(lineBreak):
						Assert.same(['FIRST', 'SECOND'], lineBreak.bodies.map(body -> body.delimiter));
						Assert.equals(
							'\tfirst\n', ShellHeredocDelimiter.read(first.token, first.target).bodyText(lineBreak, lineBreak.bodies[0])
						);
						Assert.equals(
							'second\n \tspace\n',
							ShellHeredocDelimiter.read(second.token, second.target).bodyText(lineBreak, lineBreak.bodies[1])
						);
					case _: Assert.fail('expected the pending bodies after both commands');
				}
			case _:
				Assert.fail('expected a prefixed and an inline heredoc');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-GENERATED-WRITER-DROPS-BATCH')
	public function testBodiesDrainAcrossLayoutAfterConnectors(): Void {
		for (connector in [';', '&', '|', '&&', '||']) {
			final source: String = 'run <\\\n<\\\n-EOF $connector \t# header\r\n\tbody\r\n\tEOF\r\nnext';
			assertRoundTrip(source);
		}
		assertRoundTrip('cat <<EOF; # final header\nbody\nEOF');
	}

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-DROPS-RECOVERY-ERROR')
	@:killer('M-SHELL-DEFERRED-FAST-EOF-REJECTS')
	public function testTolerantParserKeepsUnterminatedBodyAndError(): Void {
		final header: String = 'cat <<EOF # header\n';
		for (source in ['${header}unfinished', 'cat <<EOF', 'cat <<EOF; # no newline']) {
			Assert.equals(source, ShellListWriter.write(ShellListParser.parse(source), ShellWordFormat.WRITE_OPTIONS));
			final recovered = ShellListRecovery.read(source); // noqa: explicit-local-type
			Assert.equals(source.length, recovered.span.to);
			Assert.equals(1, recovered.errors.length);
			final error: ParseError = recovered.errors[0];
			final from: Int = source == '${header}unfinished' ? header.length : source.length;
			Assert.equals('EOF', error.expected);
			Assert.equals(from, error.span.from);
			Assert.equals(source.length, error.span.to);
			Assert.equals(source, error.source);
			final lineBreak = switch [recovered.value.body?.end, recovered.value.trailing] { // noqa: explicit-local-type
				case [Newline(value, _), _], [_, WithBreak({ lineBreak: value }, _)]: value;
				case _: null;
			};
			Assert.notNull(lineBreak);
			if (lineBreak == null) continue;
			Assert.equals(from, lineBreak.bodies[0].body.from);
			Assert.equals(source.length, lineBreak.bodies[0].body.to);
			Assert.isNull(lineBreak.bodies[0].terminator);
		}
	}

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-IGNORES-CONTINUATIONS')
	@:killer('M-SHELL-HEREDOC-CONTINUES-QUOTED-BODY')
	@:killer('M-SHELL-HEREDOC-STRIPS-CONTINUED-TABS')
	public function testBodyContinuationsDetermineTheTerminator(): Void {
		final examples: Array<{
			final header: String;
			final body: String;
			final closing: String;
			final ?stripped: String;
		}> = [
			{ header: 'cat <<EOF\n', body: 'body\n', closing: 'EO\\\nF\n' },
			{ header: 'cat <<EOF\n', body: 'body\\\nEOF\n', closing: 'EOF\n' },
			{ header: "cat <<'EOF'\n", body: 'body\\\n', closing: 'EOF\n' },
			{ header: "cat <<'EOF'\n", body: 'EO\\\nF\n', closing: 'EOF\n' },
			{ header: 'cat <<EOF\n', body: 'body\\\\\n', closing: 'EOF\n' },
			{
				header: 'cat <<-EOF\r\n',
				body: '\tEO\\\r\n\tF\r\n',
				closing: '\tE\\\r\nO\\\r\nF\r\n',
				stripped: 'EO\\\r\n\tF\r\n'
			},
			{
				header: 'cat <<-EOF\n',
				body: '\t\\\n\ttwo\n',
				closing: 'EOF\n',
				stripped: '\\\ntwo\n'
			},
			{
				header: 'cat <<-EOF\n',
				body: '\tone\\\n\ttwo\n\tthree\n',
				closing: '\tEOF\n',
				stripped: 'one\\\n\ttwo\nthree\n'
			},
			{
				header: 'cat <<-EOF\n',
				body: '\tone\\\n\t\\\n\ttwo\n',
				closing: 'EOF\n',
				stripped: 'one\\\n\t\\\n\ttwo\n'
			},
			{
				header: "cat <<-'EOF'\n",
				body: '\tone\\\n\ttwo\n\tthree\n',
				closing: '\tEOF\n',
				stripped: 'one\\\ntwo\nthree\n'
			},
			{
				header: 'cat <<-EOF\n',
				body: '\tone\\\\\n\ttwo\n',
				closing: 'EOF\n',
				stripped: 'one\\\\\ntwo\n'
			}
		];
		final next: String = 'printf next\n';
		final expected = ShellListParser.parse(next).body?.first; // noqa: explicit-local-type
		for (example in examples) {
			final from: Int = example.header.length + example.body.length;
			final to: Int = from + example.closing.length;
			final source: String = example.header + example.body + example.closing + next;
			final fast: ShellList = ShellListParser.parse(source);
			final recovered = ShellListRecovery.read(source); // noqa: explicit-local-type
			Assert.equals(0, recovered.errors.length);
			Assert.equals(source.length, recovered.span.to);
			Assert.equals(source, ShellListWriter.write(fast, ShellWordFormat.WRITE_OPTIONS));
			Assert.equals(1, fast.body?.rest.length);
			Assert.equals(1, recovered.value.body?.rest.length);
			final fastLink = fast.body?.rest[0]; // noqa: explicit-local-type
			final tolerantLink = recovered.value.body?.rest[0]; // noqa: explicit-local-type
			Assert.same(expected, fastLink?.next);
			switch [fastLink?.separator, tolerantLink?.separator] {
				case [Newline(fastBreak), Newline(tolerantBreak, _)]:
					final open: ShellHeredoc = invocationHeredoc(fast);
					final policy: ShellHeredocDelimiter = ShellHeredocDelimiter.read(open.token, open.target);
					for (lineBreak in [fastBreak, tolerantBreak]) {
						Assert.equals(to, lineBreak.span.to);
						Assert.equals(source.substring(lineBreak.span.from, to), lineBreak.raw);
						final body = lineBreak.bodies[0]; // noqa: explicit-local-type
						Assert.equals(example.header.length, body.body.from);
						Assert.equals(from, body.body.to);
						Assert.equals(example.body, source.substring(body.body.from, body.body.to));
						final stripped: Null<String> = example.stripped;
						if (stripped != null) Assert.equals(stripped, policy.bodyText(lineBreak, body));
						Assert.equals(from, body.terminator?.from);
						Assert.equals(to, body.terminator?.to);
						Assert.equals(example.closing, source.substring(body.terminator?.from ?? 0, body.terminator?.to ?? 0));
					}
				case _:
					Assert.fail('expected a newline with a heredoc in both parsers');
			}
			switch tolerantLink?.next.first.first {
				case Simple({ command: Invoked(_, span) }, _):
					Assert.equals('printf next', source.substring(span.from, span.to));
				case _:
					Assert.fail('expected the following invocation in the tolerant parse');
			}
		}
	}

	private function assertRoundTrip(source: String): ShellList {
		final list: ShellList = ShellListParser.parse(source);
		final written: String = ShellListWriter.write(list, ShellWordFormat.WRITE_OPTIONS);
		Assert.equals(source, written);
		Assert.same(list, ShellListParser.parse(written));
		final recovered = ShellListRecovery.read(source); // noqa: explicit-local-type
		Assert.equals(0, recovered.errors.length);
		Assert.equals(0, recovered.span.from);
		Assert.equals(source.length, recovered.span.to);
		return list;
	}

	private function invocationHeredoc(list: ShellList): ShellHeredoc {
		return switch list.body?.first.first.first {
			case Simple({ command: Invoked({ arguments: [{ item: Heredoc(open) }] }) }): open;
			case _: throw new haxe.Exception('expected one heredoc argument');
		};
	}

}
