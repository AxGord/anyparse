package unit.grammar.shell;

import unit.grammar.shell.ShellListAssertions.roundTrip;

/** The generated list entries retain shell function bodies and expression command spelling. */
@:nullSafety(Strict) final class ShellExpressionTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-FUNCTION')
	public function testBareFunctionKeepsBodyHeredocAndRedirect(): Void {
		final source: String = "build-step ( )\n{\n cat <<'END'\n]] (( ) # body text\nEND\n} >>out\n";
		for (list in roundTrip(source)) switch list.body?.first.first.first {
			case Function({ header: Bare(header), body: { block: Group(group), redirects: [{ item: Redirected(redirect) }] } }):
				Assert.equals(' ( )', (header.parens: String));
				Assert.equals('>>', redirect.token);
				switch group.end {
					case Newline(lineBreak): Assert.same(['END'], lineBreak.bodies.map(body -> body.delimiter));
					case _: Assert.fail('expected a newline to drain the function body heredoc');
				}
			case _:
				Assert.fail('expected a function with a redirected brace body');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-FUNCTION')
	public function testKeywordFunctionWithAndWithoutParentheses(): Void {
		final sources: Array<String> = [
			'function run                                \t \n( : )\n',
			'fun\\\nction run ( )\n( : )\n'
		];
		for (index => source in sources) for (list in roundTrip(source)) switch list.body?.first.first.first {
			case Function({ header: Keyword(header), body: { block: Subshell(_) } }):
				Assert.equals(index == 1 ? ' ( )' : '', (header.parens: String));
			case _:
				Assert.fail('expected a keyword function with a subshell body');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-CONDITIONAL')
	public function testConditionalInPipelineKeepsWordsSymbolsAndRedirect(): Void {
		final source: String = "input | [[ ($value == ']]' || $value =~ a(b|c)) && $value < z ]] 2>log\n";
		for (list in roundTrip(source)) switch list.body?.first.first.rest[0].next {
			case Command(Compound({ block: Conditional(command), redirects: [{ item: Redirected(redirect) }] })):
				Assert.equals('>', redirect.token);
				Assert.isTrue(command.first.token.match(Symbol('(')));
				final symbols: Array<String> = [];
				for (element in command.rest) switch element.token {
					case Symbol(text):
						symbols.push(text);
					case Word(_):
				}
				Assert.same(['||', '(', '|', ')', ')', '&&', '<'], symbols);
			case _:
				Assert.fail('expected a redirected double bracket command on the right of the pipe');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-CONDITIONAL')
	public function testConditionalKeepsContinuedDelimitersAndBracketWord(): Void {
		final open: String = '[\\\n[';
		final close: String = ']\\\n]';
		for (list in roundTrip('$open x == []] $close\n')) switch list.body?.first.first.first {
			case Compound({ block: Conditional(command) }):
				Assert.equals(open, (command.open: String));
				Assert.equals(close, (command.close: String));
				Assert.equals(2, command.rest.length);
			case _:
				Assert.fail('expected a double bracket command with a bracket word');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-ARITHMETIC')
	public function testArithmeticKeepsNestedExpressionAndContinuedOpening(): Void {
		final open: String = '(\\\n(';
		final source: String = '$open total += (2 + $$n) << 1 \\\n)) && ( echo done )\n';
		for (list in roundTrip(source)) switch list.body?.first {
			case { first: { first: Compound({ block: Arithmetic(command) }) }, rest: [{ next: next }] }:
				Assert.equals(open, (command.open: String));
				Assert.equals('))', (command.close: String));
				Assert.isTrue(command.expression[1].match(Parenthesized([Text(_), Expanded(Parameter(_))])));
				Assert.isTrue(next.first.match(Compound({ block: Subshell(_) })));
			case _:
				Assert.fail('expected arithmetic followed by an ordinary subshell');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-ACCEPTS-UNCLOSED-CONDITIONAL')
	public function testConditionalOpeningIsReservedOnlyAsAnEntireCommandWord(): Void {
		for (source in ['[[name ]]', 'functionary [[ ]]']) for (list in roundTrip(source))
			Assert.isTrue(list.body?.first.first.first.match(Simple(_)) == true);
		final incomplete: String = '[[ unfinished';
		Assert.raises(ShellListParser.parse.bind(incomplete), ParseError);
		Assert.raises(ShellListRecovery.read.bind(incomplete), ParseError);
	}

	@:pin('control')
	@:killer('M-SHELL-EXPRESSION-LOSES-FUNCTION')
	public function testPaddedSpacingDistinguishesArgumentsFromFunctionParens(): Void {
		final padding: String = '                                \t \\\r\n  ';
		for (list in roundTrip('run${padding}arg')) Assert.isTrue(list.body?.first.first.first.match(Simple(_)) == true);
		for (list in roundTrip('run$padding($padding) { :; }')) switch list.body?.first.first.first {
			case Function({ header: Bare(header) }):
				Assert.equals('$padding($padding)', (header.parens: String));
			case _:
				Assert.fail('expected a function with padded parentheses');
		}
	}

}
