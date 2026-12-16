package unit.cli.gate;

/** Each fixture compares every statement and stage, including the evidence kept outside the words. */
@:nullSafety(Strict) class GateShellTest extends Test {

	@:killer('M-GATE-SHELL-PIPE-STATEMENT')
	@:pin('control')
	public function testParseSeparatesStatementsAndPipelines(): Void {
		assertCases([
			{ line: 'first &&>(make output)', parsed: [[stage(['first'])], [stage([], [], ['make output'])]] },
			{
				line: "find 'a;b' x | count -1 && print y # tail",
				parsed: [[stage(['find', 'a;b', 'x']), stage(['count', '-1'])], [stage(['print', 'y'])]]
			},
			{
				line: 'a|&b||c&d;(e)\nf\r\tg',
				parsed: [
					[stage(['a']), stage(['b'])],
					[stage(['c'])],
					[stage(['d'])],
					[stage(['e'])],
					[stage(['f', 'g'])]
				]
			},
			{ line: 'word#suffix # comment\nnext', parsed: [[stage(['word#suffix'])], [stage(['next'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-EMPTY-STATEMENT')
	@:pin('control')
	public function testEndStatementOmitsEmptyStatements(): Void {
		assertCases([
			{ line: '', parsed: [] },
			{ line: ';;()|# comment', parsed: [] },
			{ line: '| a || ; | b | \n', parsed: [[stage(['a'])], [stage(['b'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-DROP-NESTED-STAGE')
	@:pin('control')
	public function testEndStageKeepsInputAndSubstitutionOnlyStages(): Void {
		assertCases([
			{ line: '> out | < in | <(make input) | done', parsed: [[stage([], ['in']), stage([], [], ['make input']), stage(['done'])]] },
			{ line: '>(consume output)', parsed: [[stage([], [], ['consume output'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-DROP-EMPTY-WORD')
	@:pin('control')
	public function testFlushWordKeepsExplicitEmptyWords(): Void {
		assertCases([
			{ line: "print '' \"\" a''b 'c d'e", parsed: [[stage(['print', '', '', 'ab', 'c de'])]] },
			{ line: 'print a\\ b\\;c joined\\\nword', parsed: [[stage(['print', 'a b;c', 'joinedword'])]] },
			{ line: 'print \\', parsed: [[stage(['print', ''])]] }
		]);
	}

	@:killer('M-GATE-SHELL-QUOTE-BOUNDARY')
	@:pin('control')
	public function testQuotedBodyStopsAtItsDelimiter(): Void {
		assertCases([
			{ line: "print 'a|b' next", parsed: [[stage(['print', 'a|b', 'next'])]] },
			{ line: "print 'unfinished", parsed: [[stage(['print', 'unfinished'])]] },
			{
				line: 'print before`make item`after `unfinished',
				parsed: [[stage(['print', 'beforeafter', ''], [], ['make item', 'unfinished'])]]
			}
		]);
	}

	@:killer('M-GATE-SHELL-DOUBLE-ESCAPES')
	@:pin('control')
	public function testDoubleQuotesKeepWordsAndCollectSubstitutions(): Void {
		assertCases([
			{ line: "print \"$NAME\"", parsed: [[stage(['print', "$NAME"])]] },
			{ line: "print \"$(make item)\" `make other` 2>&1", parsed: [[stage(['print', '', ''], [], ['make item', 'make other'])]] },
			{ line: 'print \"pre`make item`post\" \"a; b\"tail', parsed: [[stage(['print', 'prepost', 'a; btail'], [], ['make item'])]] },
			{ line: "print \"\\\"\\\\\\$\\`\\q\\\nz\"", parsed: [[stage(['print', "\"\\$`\\qz"])]] },
			{ line: 'print \"unfinished\\', parsed: [[stage(['print', 'unfinished\\'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-PAREN-DEPTH')
	@:pin('control')
	public function testClosingParenSkipsNestedAndQuotedParentheses(): Void {
		assertCases([
			{
				line: "print $(make \"prefix ) suffix\" after)end",
				parsed: [[stage(['print', 'end'], [], ['make "prefix ) suffix" after'])]]
			},
			{
				line: "print pre$(make (one) ')' \"\\\")\" \\))post",
				parsed: [[stage(['print', 'prepost'], [], ["make (one) ')' \"\\\")\" \\)"])]]
			},
			{ line: "print $((1 + (2))) \"$((3 + 4))\" end", parsed: [[stage(['print', '', "$((3 + 4))", 'end'])]] },
			{ line: "print $(", parsed: [[stage(['print', ''], [], [''])]] },
			{ line: "print $(make item", parsed: [[stage(['print', ''], [], ['make ite'])]] },
			{ line: "print $(make 'item", parsed: [[stage(['print', ''], [], ["make 'ite"])]] },
			{ line: "print $(make \"item", parsed: [[stage(['print', ''], [], ['make "ite'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-INPUT-REDIRECT')
	@:pin('control')
	public function testRedirectionKeepsOnlyFileInputs(): Void {
		assertCases([
			{ line: 'read arg&>x next', parsed: [[stage(['read', 'arg', 'next'])]] },
			{ line: 'read &>>| count item', parsed: [[stage(['read']), stage(['item'])]] },
			{ line: 'read >>| count item', parsed: [[stage(['read']), stage(['item'])]] },
			{ line: 'read >|x next', parsed: [[stage(['read', 'next'])]] },
			{ line: 'read >x next', parsed: [[stage(['read', 'next'])]] },
			{ line: 'read >&2 next', parsed: [[stage(['read', 'next'])]] },
			{ line: 'read <&3 next', parsed: [[stage(['read', 'next'])]] },
			{ line: 'read 3< file', parsed: [[stage(['read'], ['file'])]] },
			{ line: 'read <a<b tail', parsed: [[stage(['read', 'tail'], ['a', 'b'])]] },
			{
				line: "read 3<'first file' <second <&4 <<<word 2>&1 >>out >|other &>>log",
				parsed: [[stage(['read'], ['first file', 'second'])]]
			},
			{ line: 'read item<in next >&2 &>log >final', parsed: [[stage(['read', 'item', 'next'], ['in'])]] },
			{ line: 'read 3 <file 0<empty', parsed: [[stage(['read', '3'], ['file', 'empty'])]] }
		]);
	}

	@:killer('M-GATE-SHELL-HEREDOC-END')
	@:pin('control')
	public function testSkipHeredocsConsumesBodiesInOrder(): Void {
		assertCases([
			{ line: 'read <<EOF > out\nignored | body\nEOF\nnext', parsed: [[stage(['read'])], [stage(['next'])]] },
			{ line: "read <<'ONE' <<-TWO\nskip ONE\nONE\n\tskip TWO\n\tTWO\r\nnext", parsed: [[stage(['read'])], [stage(['next'])]] },
			{ line: 'read <<EOF\nEOF', parsed: [[stage(['read'])]] },
			{ line: 'read <<EOF\nunfinished', parsed: [[stage(['read'])]] }
		]);
	}

	private function assertCases(cases: Array<{ final line: String; final parsed: Array<Array<HookStage>>; }>): Void {
		for (entry in cases) {
			Assert.same(entry.parsed, GateAstReader.parse(entry.line), entry.line);
			Assert.same(entry.parsed, new GateShell(entry.line).parse(), entry.line);
		}
	}

	private function stage(words: Array<String>, ?inputs: Array<String>, ?nested: Array<String>): HookStage {
		return { words: words, inputs: inputs ?? [], nested: nested ?? [] };
	}

}
