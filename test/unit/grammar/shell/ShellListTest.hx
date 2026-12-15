package unit.grammar.shell;

import anyparse.grammar.shell.ShellSimpleCommand;
import anyparse.runtime.Span;

@:nullSafety(Strict) final class ShellListTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-LIST-DROPS-LEADING-COMMENTS')
	@:killer('M-SHELL-LIST-SPLITS-CRLF-CONTINUATION')
	public function testRoundTripPreservesCommentsLayoutAndWords(): Void {
		final samples: Array<String> = [
			'',
			' \t# comment without newline',
			'\r\n# one\r\n\t# two\n',
			" \t# before\n  printf '%s' one#literal '#quoted' \\#escaped 雪 \t# after\n\n  echo done # EOF",
			'echo a\\\nb \\\n  c; \\\n# between\n\techo d',
			"printf '%s' <(cat) >(cat)>out",
			'command # \\ stays in the comment\nnext',
			'echo a |\\\n& cat &\\\n& next; echo x 2>\\\n>log'
		];
		for (sample in samples) assertRoundTrip(sample);

		final continuedWord: ShellList = assertRoundTrip('echo a\\\r\nb');
		Assert.equals(0, continuedWord.body?.rest.length);
		switch continuedWord.body?.first.first.first {
			case Simple({ command: Invoked(invocation) }):
				Assert.equals(1, invocation.arguments.length);
				Assert.isTrue(invocation.arguments[0].item.match(Word(_)));
			case _:
				Assert.fail('expected a command with a continued argument');
		}

		final continuedAssignment: ShellList = assertRoundTrip('VALUE=a\\\r\nb echo ok');
		Assert.equals(0, continuedAssignment.body?.rest.length);
		switch continuedAssignment.body?.first.first.first {
			case Simple({ command: Prefixed(command) }):
				Assert.isTrue(command.first.item.match(Assigned({ binding: 'VALUE=' })));
				Assert.equals(
					'echo',
					command.invocation == null
						? null : ShellListWriter.writeShellListWordNode(command.invocation.name.word, ShellWordFormat.WRITE_OPTIONS)
				);
			case _:
				Assert.fail('expected an invocation after a continued assignment');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-LIST-LOSES-SEQUENTIAL-SEPARATOR')
	public function testListAndPipelinePrecedence(): Void {
		final source: String = '! first|second |& third && # comment\n fourth || fifth; sixth &\n seventh\n eighth;';
		final list: ShellList = assertRoundTrip(source);
		switch list.body {
			case null:
				Assert.fail('expected a list body');
			case body:
				Assert.equals('!', body.first.first.negation.token);
				Assert.same(['|', '|&'], body.first.first.rest.map(link -> (link.token: String)));
				Assert.same(['&&', '||'], body.first.rest.map(link -> (link.token: String)));
				Assert.equals(3, body.rest.length);
				Assert.isTrue(body.rest[0].separator.match(Sequential));
				Assert.isTrue(body.rest[1].separator.match(Background(_)));
				Assert.isTrue(body.rest[2].separator.match(Newline(_)));
				Assert.isTrue(body.end.match(Sequential));
		}
		final literal: ShellList = ShellListParser.parse('!literal never');
		Assert.equals('', literal.body?.first.first.negation.token);
	}

	@:pin('control')
	@:killer('M-SHELL-COMMAND-LOSES-EMPTY-ASSIGNMENTS')
	public function testAssignmentsAndRedirectionsCanPrecedeInvocation(): Void {
		final source: String = "  EMPTY= 2>log VALUE='a b' EXTRA+=x run mode=arg 4>&1";
		final list: ShellList = assertRoundTrip(source);
		switch list.body?.first.first.first {
			case Simple({ command: Prefixed(command) }):
				Assert.isTrue(command.first.item.match(Assigned({ binding: 'EMPTY=', value: [] })));
				Assert.equals(3, command.prefixes.length);
				Assert.isTrue(command.prefixes[0].item.match(Redirected({ descriptor: '2', token: '>' })));
				Assert.isTrue(command.prefixes[1].item.match(Assigned({ binding: 'VALUE=' })));
				Assert.isTrue(command.prefixes[2].item.match(Assigned({ binding: 'EXTRA+=' })));
				switch command.invocation {
					case null: Assert.fail('expected an invocation');
					case invocation:
						Assert.equals('run', ShellListWriter.writeShellListWordNode(invocation.name.word, ShellWordFormat.WRITE_OPTIONS));
						Assert.isTrue(invocation.arguments[0].item.match(Word(_)));
						Assert.isTrue(invocation.arguments[1].item.match(Redirected({ descriptor: '4', token: '>&' })));
				}
			case _:
				Assert.fail('expected a prefixed command');
		}
		for (sample in ['A= B=2', '>out', '{fd}<>file', 'A=#literal', 'FO\\\nO=value']) {
			final prefixOnly: ShellList = assertRoundTrip(sample);
			switch prefixOnly.body?.first.first.first {
				case Simple({ command: Prefixed(command) }):
					Assert.isNull(command.invocation);
				case _:
					Assert.fail('expected an assignment or redirection without an invocation');
			}
		}
	}

	@:pin('control')
	@:killer('M-SHELL-REDIRECTION-LOSES-DESCRIPTORS')
	public function testRedirectionOperatorsAndDescriptors(): Void {
		final operators: Array<String> = ['<', '>', '>>', '>|', '<>', '<&', '>&', '&>', '&>>', '<<<'];
		for (token in operators) {
			final descriptor: String = switch token {
				case '<', '>>', '>&': '2';
				case '>', '<>', '<<<': '{fd}';
				case _: '';
			}
			final list: ShellList = assertRoundTrip('run $descriptor$token \t"target"');
			switch list.body?.first.first.first {
				case Simple({ command: Invoked(invocation) }):
					Assert.equals(1, invocation.arguments.length);
					switch invocation.arguments[0].item {
						case Word(_), Heredoc(_): Assert.fail('expected an ordinary redirection argument');
						case Redirected(redirection):
							Assert.equals(descriptor, redirection.descriptor);
							Assert.equals(token, redirection.token);
							Assert.equals(' \t', redirection.beforeTarget);
							Assert.equals(
								'"target"',
								redirection.target == null
									? null : ShellListWriter.writeShellListWordNode(redirection.target.word, ShellWordFormat.WRITE_OPTIONS)
							);
					}
				case _:
					Assert.fail('expected an invocation');
			}
		}
		assertRoundTrip('run 2 >out 2&>both > >(cat)');
	}

	@:pin('control')
	@:killer('M-SHELL-LIST-RECOVERY-LOSES-SOURCE')
	@:killer('M-SHELL-EOF-REF-DROPS-DIAGNOSTIC')
	public function testTolerantListPreservesRecoveredWordSpan(): Void {
		final source: String = 'echo ok && printf "unterminated';
		final result: { final span: Span; final errors: Array<ParseError>; } = ShellListRecovery.read(source);
		Assert.equals(0, result.span.from);
		Assert.equals(source.length, result.span.to);
		Assert.equals(1, result.errors.length);
		Assert.equals('"', result.errors[0].expected);
		Assert.equals(source, result.errors[0].source);
		Assert.equals(source.length, result.errors[0].span.from);
		Assert.equals(source, ShellListWriter.write(ShellListParser.parse(source), ShellWordFormat.WRITE_OPTIONS));
	}

	@:pin('control')
	@:killer('M-SHELL-REDIRECTION-CONSUMES-HEREDOC')
	public function testMissingRedirectTargetsAndPendingHeredoc(): Void {
		for (source in ['run >', 'run > # missing', 'run <<']) Assert.raises(ShellListParser.parse.bind(source), ParseError);
		final pending: ShellList = ShellListParser.parse('run <<EOF');
		switch pending.body?.first.first.first {
			case Simple({ command: Invoked({ arguments: [{ item: Heredoc(open) }] }) }):
				Assert.equals('EOF', open.target);
			case _:
				Assert.fail('expected a pending heredoc');
		}
	}

	private function assertRoundTrip(source: String): ShellList {
		final parsed: ShellList = ShellListParser.parse(source);
		final written: String = ShellListWriter.write(parsed, ShellWordFormat.WRITE_OPTIONS);
		Assert.equals(source, written);
		Assert.same(parsed, ShellListParser.parse(written));
		final recovered: { final span: Span; final errors: Array<ParseError>; } = ShellListRecovery.read(source);
		Assert.equals(0, recovered.errors.length);
		Assert.equals(0, recovered.span.from);
		Assert.equals(source.length, recovered.span.to);
		return parsed;
	}

}
