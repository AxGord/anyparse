package unit.cli.gate;

@:nullSafety(Strict) final class GateAstReaderTest extends Test {

	@:pin('control')
	@:killer('M-GATE-AST-PIPE')
	public function testPipelineAndStatementParity(): Void {
		assertStages('first &&>(make output)', [[stage(['first'])], [stage([], [], ['make output'])]]);
		assertStages(
			"find 'a;b' x | count -1 && print y # tail",
			[[stage(['find', 'a;b', 'x']), stage(['count', '-1'])], [stage(['print', 'y'])]]
		);
		assertStages('a|&b||c&d;(e)\nf\r\tg', [
			[stage(['a']), stage(['b'])],
			[stage(['c'])],
			[stage(['d'])],
			[stage(['e'])],
			[stage(['f', 'g'])]
		]);
		assertStages('word#suffix # comment\nnext', [[stage(['word#suffix'])], [stage(['next'])]]);
		assertStages('! a |\nb', [[stage(['!', 'a'])], [stage(['b'])]]);
		assertStages('a | (b) | c', [[stage(['a'])], [stage(['b'])], [stage(['c'])]]);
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
		assertStages('', []);
		assertStages(';;()|# comment', []);
		assertStages('| a || ; | b | \n', [[stage(['a'])], [stage(['b'])]]);
		assertStages('a | | b', [[stage(['a']), stage(['b'])]]);
		assertStages('a; | b', [[stage(['a'])], [stage(['b'])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-NESTED-STAGE', 'M-GATE-AST-ARITHMETIC-COMMAND')
	public function testNonWordStageParity(): Void {
		assertStages('> out | < in | <(make input) | done', [[stage([], ['in']), stage([], [], ['make input']), stage(['done'])]]);
		assertStages('>(consume output)', [[stage([], [], ['consume output'])]]);
		Assert.same([[{ words: [], inputs: [], nested: ['count'] }]], GateAstReader.parse('(( total = $(count) ))'));
		Assert.same(
			[[{ words: [], inputs: [], nested: ['count', 'offset'] }]], GateAstReader.parse('(( total = ($(count) + "$(offset)") ))')
		);
	}

	@:pin('control')
	@:killer('M-GATE-AST-EMPTY-WORD')
	public function testExplicitEmptyWordParity(): Void {
		assertStages("print '' \"\" a''b 'c d'e", [[stage(['print', '', '', 'ab', 'c de'])]]);
		assertStages('print a\\ b\\;c joined\\\nword', [[stage(['print', 'a b;c', 'joinedword'])]]);
		assertStages('print \\', [[stage(['print', ''])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-SINGLE-QUOTE')
	public function testQuoteBoundaryParity(): Void {
		assertStages("print 'a|b' next", [[stage(['print', 'a|b', 'next'])]]);
		assertStages("print 'unfinished", [[stage(['print', 'unfinished'])]]);
		assertStages('print before`make item`after `unfinished', [[stage(['print', 'beforeafter', ''], [], ['make item', 'unfinished'])]]);
		assertStages("grep -rn --include='*.yaml' --include='*.md' -e 'x' .claude/workflows/", [
			[
				stage([
					'grep',
					'-rn',
					'--include=*.yaml',
					'--include=*.md',
					'-e',
					'x',
					'.claude/workflows/'
				])
			]
		]);
		assertStages("grep -rn --include='*.sh' --include='*.ts' -e 'settings.json' .", [
			[
				stage(['grep', '-rn', '--include=*.sh', '--include=*.ts', '-e', 'settings.json', '.'])
			]
		]);
		assertStages("grep -n x \"$output\"", [[stage(['grep', '-n', 'x', "$output"])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-DOUBLE-ESCAPE')
	public function testDoubleQuoteParity(): Void {
		assertStages("print \"$NAME\"", [[stage(['print', "$NAME"])]]);
		assertStages("print \"$(make item)\" `make other` 2>&1", [[stage(['print', '', ''], [], ['make item', 'make other'])]]);
		assertStages('print \"pre`make item`post\" \"a; b\"tail', [[stage(['print', 'prepost', 'a; btail'], [], ['make item'])]]);
		assertStages("print \"\\\"\\\\\\$\\`\\q\\\nz\"", [[stage(['print', "\"\\$`\\qz"])]]);
		assertStages('print \"unfinished\\', [[stage(['print', 'unfinished\\'])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-COMMAND-BOUNDARY')
	@:killer('M-GATE-AST-INCOMPLETE-COMMAND')
	@:killer('M-GATE-AST-BRACED-COMMAND', 'M-GATE-AST-DOUBLE-DEFAULT-COMMAND')
	public function testSubstitutionBoundaryParity(): Void {
		assertStages("print $(make \"prefix ) suffix\" after)end", [[stage(['print', 'end'], [], ['make \"prefix ) suffix\" after'])]]);
		assertStages("print pre$(make (one) ')' \"\\\")\" \\))post", [[stage(['print', 'prepost'], [], ["make (one) ')' \"\\\")\" \\)"])]]);
		assertStages("print $((1 + (2))) \"$((3 + 4))\" end", [[stage(['print', '', "$((3 + 4))", 'end'])]]);
		assertStages("print $(", [[stage(['print', ''], [], [''])]]);
		assertStages("print $(make item", [[stage(['print', ''], [], ['make ite'])]]);
		assertStages("print $(make 'item", [[stage(['print', ''], [], ["make 'ite"])]]);
		assertStages("print $(make \"item", [[stage(['print', ''], [], ['make \"ite'])]]);
		assertStages("print ${value:-$(make item)}", [[stage(['print', "${value:-}"], [], ['make item'])]]);
		assertStages("print \"${value:-$(make item)}\"", [[stage(['print', "${value:-}"], [], ['make item'])]]);
		assertStages("print ${value:-${other:-$(make item)}}", [[stage(['print', "${value:-${other:-}}"], [], ['make item'])]]);
		assertStages("print \"${value:-${other:-$(make item)}}\"", [[stage(['print', "${value:-${other:-}}"], [], ['make item'])]]);
		assertStages("print ${value:-\"pre$(make item)post\"}", [[stage(['print', "${value:-prepost}"], [], ['make item'])]]);
		assertStages("print \"${value:-\"pre$(make item)post\"}\"", [[stage(['print', "${value:-prepost}"], [], ['make item'])]]);
		assertStages("print \"${value:-$other}\"", [[stage(['print', "${value:-$other}"])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-FILE-INPUT')
	public function testRedirectParity(): Void {
		assertStages('read arg&>x next', [[stage(['read', 'arg', 'next'])]]);
		assertStages('read &>>| count item', [[stage(['read']), stage(['item'])]]);
		assertStages('read >>| count item', [[stage(['read']), stage(['item'])]]);
		assertStages('read >|x next', [[stage(['read', 'next'])]]);
		assertStages('read >x next', [[stage(['read', 'next'])]]);
		assertStages('read >&2 next', [[stage(['read', 'next'])]]);
		assertStages('read <&3 next', [[stage(['read', 'next'])]]);
		assertStages('read 3< file', [[stage(['read'], ['file'])]]);
		assertStages('read <a<b tail', [[stage(['read', 'tail'], ['a', 'b'])]]);
		assertStages("read 3<'first file' <second <&4 <<<word 2>&1 >>out >|other &>>log", [[stage(['read'], ['first file', 'second'])]]);
		assertStages('read item<in next >&2 &>log >final', [[stage(['read', 'item', 'next'], ['in'])]]);
		assertStages('read 3 <file 0<empty', [[stage(['read', '3'], ['file', 'empty'])]]);
		assertStages("A='' < file B=value run item", [[stage(['A=', 'B=value', 'run', 'item'], ['file'])]]);
		assertStages('(run) <file', [[stage(['run'])], [stage([], ['file'])]]);
	}

	@:pin('control')
	@:killer('M-GATE-AST-HEREDOC')
	public function testHeredocParity(): Void {
		assertStages('read <<EOF > out\nignored | body\nEOF\nnext', [[stage(['read'])], [stage(['next'])]]);
		assertStages("read <<'ONE' <<-TWO\nskip ONE\nONE\n\tskip TWO\n\tTWO\r\nnext", [[stage(['read'])], [stage(['next'])]]);
		assertStages('read <<EOF\nEOF', [[stage(['read'])]]);
		assertStages('read <<EOF\nunfinished', [[stage(['read'])]]);
		assertStages('run > | <<EOF next\nbody\nEOF\npost', [[stage(['run']), stage(['next'])], [stage(['post'])]]);
		assertStages('run > | <(make) <<EOF tail\nbody\nEOF\npost', [[stage(['run']), stage(['tail'], [], ['make'])], [stage(['post'])]]);
		assertStages('run > | (>(make)) <<EOF\nbody\nEOF\nnext', [[stage(['run'])], [stage([], [], ['make'])], [stage(['next'])]]);
	}

	private function assertWords(line: String, expected: Array<Array<Array<String>>>): Void {
		Assert.same(expected, GateAstReader.parse(line).map(pipeline -> pipeline.map(stage -> stage.words)), line);
	}

	private function assertStages(line: String, expected: Array<Array<HookStage>>): Void {
		Assert.same(expected, GateAstReader.parse(line), line);
	}

	private function stage(words: Array<String>, ?inputs: Array<String>, ?nested: Array<String>): HookStage {
		return { words: words, inputs: inputs ?? [], nested: nested ?? [] };
	}

}
