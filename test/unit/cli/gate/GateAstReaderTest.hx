package unit.cli.gate;

import anyparse.grammar.shell.GateAstReader;

@:nullSafety(Strict) final class GateAstReaderTest extends Test {

	@:pin('control')
	@:killer('M-GATE-AST-PIPE')
	public function testPipelineAndStatementParity(): Void {
		assertParity([
			'first &&>(make output)',
			"find 'a;b' x | count -1 && print y # tail",
			'a|&b||c&d;(e)\nf\r\tg',
			'word#suffix # comment\nnext',
			'! a |\nb',
			'a | (b) | c'
		]);
		assertWords('{ inside; } | after', [[['inside']], [['after']]]);
		assertWords('task() { worker; } | after', [[['worker']], [['after']]]);
		assertWords('a | if first; then yes; elif second; then alternate; else fallback; fi | next', [
			[['a']],
			[['first']],
			[['yes']],
			[['second']],
			[['alternate']],
			[['fallback']],
			[['next']]
		]);
		assertWords('while ready; do work; done | next', [[['ready']], [['work']], [['next']]]);
		assertWords('for x in first; { body; } | next', [[['for', 'x', 'in', 'first']], [['body']], [['next']]]);
		assertWords("for x in 'one two' last; do body; done", [[['for', 'x', 'in', 'one two', 'last']], [['body']]]);
		assertWords('for item; do collect; done', [[['for', 'item']], [['collect']]]);
		assertWords("select item in 'one two'; do pick; done", [[['select', 'item', 'in', 'one two']], [['pick']]]);
		assertWords('for ((i=0;i<2;i++)); do body; done | next', [[['body']], [['next']]]);
		assertWords('case item in one) first;; two) second;; esac | next', [[['item']], [['first']], [['second']], [['next']]]);
		assertWords('[[ a && b ]]', [[['[[', 'a', '&&', 'b', ']]']]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-EMPTY-STATEMENT')
	public function testRecoveryFragmentParity(): Void {
		assertParity(['', ';;()|# comment', '| a || ; | b | \n', 'a | | b', 'a; | b']);
	}

	@:pin('control')
	@:killer('M-GATE-AST-NESTED-STAGE', 'M-GATE-AST-ARITHMETIC-COMMAND')
	public function testNonWordStageParity(): Void {
		assertParity(['> out | < in | <(make input) | done', '>(consume output)']);
		Assert.same([[{ words: [], inputs: [], nested: ['count'] }]], GateAstReader.parse('(( total = $(count) ))'));
		Assert.same(
			[[{ words: [], inputs: [], nested: ['count', 'offset'] }]], GateAstReader.parse('(( total = ($(count) + "$(offset)") ))')
		);
	}

	@:pin('control')
	@:killer('M-GATE-AST-EMPTY-WORD')
	public function testExplicitEmptyWordParity(): Void {
		assertParity(["print '' \"\" a''b 'c d'e", 'print a\\ b\\;c joined\\\nword', 'print \\']);
	}

	@:pin('control')
	@:killer('M-GATE-AST-SINGLE-QUOTE')
	public function testQuoteBoundaryParity(): Void {
		assertParity([
			"print 'a|b' next",
			"print 'unfinished",
			'print before`make item`after `unfinished',
			"grep -rn --include='*.yaml' --include='*.md' -e 'x' .claude/workflows/",
			"grep -rn --include='*.sh' --include='*.ts' -e 'settings.json' .",
			"grep -n x \"$output\""
		]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-DOUBLE-ESCAPE')
	public function testDoubleQuoteParity(): Void {
		assertParity([
			"print \"$NAME\"",
			"print \"$(make item)\" `make other` 2>&1",
			'print "pre`make item`post" "a; b"tail',
			"print \"\\\"\\\\\\$\\`\\q\\\nz\"",
			'print "unfinished\\'
		]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-COMMAND-BOUNDARY')
	@:killer('M-GATE-AST-INCOMPLETE-COMMAND')
	@:killer('M-GATE-AST-BRACED-COMMAND', 'M-GATE-AST-DOUBLE-DEFAULT-COMMAND')
	public function testSubstitutionBoundaryParity(): Void {
		assertParity([
			"print $(make \"prefix ) suffix\" after)end",
			"print pre$(make (one) ')' \"\\\")\" \\))post",
			"print $((1 + (2))) \"$((3 + 4))\" end",
			"print $(",
			"print $(make item",
			"print $(make 'item",
			"print $(make \"item",
			"print ${value:-$(make item)}",
			"print \"${value:-$(make item)}\"",
			"print ${value:-${other:-$(make item)}}",
			"print \"${value:-${other:-$(make item)}}\"",
			"print ${value:-\"pre$(make item)post\"}",
			"print \"${value:-\"pre$(make item)post\"}\"",
			"print \"${value:-$other}\""
		]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-FILE-INPUT')
	public function testRedirectParity(): Void {
		assertParity([
			'read arg&>x next',
			'read &>>| count item',
			'read >>| count item',
			'read >|x next',
			'read >x next',
			'read >&2 next',
			'read <&3 next',
			'read 3< file',
			'read <a<b tail',
			"read 3<'first file' <second <&4 <<<word 2>&1 >>out >|other &>>log",
			'read item<in next >&2 &>log >final',
			'read 3 <file 0<empty',
			"A='' < file B=value run item",
			'(run) <file'
		]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-HEREDOC')
	public function testHeredocParity(): Void {
		assertParity([
			'read <<EOF > out\nignored | body\nEOF\nnext',
			"read <<'ONE' <<-TWO\nskip ONE\nONE\n\tskip TWO\n\tTWO\r\nnext",
			'read <<EOF\nEOF',
			'read <<EOF\nunfinished',
			'run > | <<EOF next\nbody\nEOF\npost',
			'run > | <(make) <<EOF tail\nbody\nEOF\npost',
			'run > | (>(make)) <<EOF\nbody\nEOF\nnext'
		]);
	}

	private function assertWords(line: String, expected: Array<Array<Array<String>>>): Void {
		Assert.same(expected, GateAstReader.parse(line).map(pipeline -> pipeline.map(stage -> stage.words)), line);
	}

	private function assertParity(lines: Array<String>): Void {
		for (line in lines) Assert.same(new GateShell(line).parse(), GateAstReader.parse(line), line);
	}

}
