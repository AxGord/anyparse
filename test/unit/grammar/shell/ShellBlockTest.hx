package unit.grammar.shell;

/** The generated list readers and writer preserve nested compound commands. */
@:nullSafety(Strict) final class ShellBlockTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-BLOCK-LOSES-SUBSHELL-CLOSER')
	public function testNestedBlocksInPipelineStages(): Void {
		final source: String = '!({\r\n\t echo "}" ;\r\n} 2>log)\t|& { (printf ok); } >>out';
		final list: ShellList = assertRoundTrip(source);
		final pipeline = list.body?.first.first; // noqa: explicit-local-type
		Assert.equals('!', pipeline?.negation.token);
		switch pipeline?.first {
			case Compound({ block: Subshell(subshell) }):
				switch subshell.body.first.first.first {
					case Compound({ block: Group(group), redirects: [{ item: Redirected(redirect) }] }):
						Assert.isTrue(group.end.match(Sequential));
						Assert.equals('2', redirect.descriptor);
					case _: Assert.fail('expected a redirected group in the subshell');
				}
			case _:
				Assert.fail('expected a subshell on the left of the pipe');
		}
		switch pipeline?.rest[0].next {
			case Compound({ block: Group(group), redirects: [{ item: Redirected(redirect) }] }):
				Assert.isTrue(group.first.first.first.match(Compound({ block: Subshell(_) })));
				Assert.equals('>>', redirect.token);
			case _:
				Assert.fail('expected a redirected group on the right of the pipe');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-BLOCK-ALLOWS-UNTERMINATED-GROUP-LIST')
	@:killer('M-SHELL-BLOCK-ACCEPTS-BARE-CLOSER')
	public function testBracesAndGroupTerminators(): Void {
		for (source in [
			'echo { } {file} \\} "{"',
			'{file} command',
			'X=y } command',
			'2>out {',
			'{ X=y }; }',
			'({ echo }; })',
			'{\\\r\n echo }more; }',
			'{ echo hi &}',
			'(VAR=ok)'
		]) assertRoundTrip(source);

		for (source in [
			'}',
			'()',
			'(echo ok',
			'{ ; }',
			'{ (echo ok) }',
			'{ echo ok; }suffix',
			'{ echo ok;',
			'{ echo ok && }'
		]) Assert.raises(ShellListParser.parse.bind(source), ParseError);
	}

	@:pin('control')
	@:killer('M-SHELL-BLOCK-SKIPS-DEFERRED-BODIES')
	public function testHeredocsDrainAcrossBlockBoundaries(): Void {
		final source: String = 'cat <<OUT | (\nouter ) }\nOUT\n{ cat <<INNER\n}) not syntax\nINNER\n}\n) <<AFTER\nlate\nAFTER\n';
		final list: ShellList = assertRoundTrip(source);
		for (script in ['(cat <<END)\nbody ) }\nEND\n', '{ cat <<END; }\nbody ) }\nEND\n']) switch assertRoundTrip(script).body?.end {
			case Newline(lineBreak):
				Assert.same(['END'], lineBreak.bodies.map(body -> body.delimiter));
			case _:
				Assert.fail('expected a pending heredoc after the block closer');
		}
		switch list.body?.first.first.rest[0].next {
			case Compound({ block: Subshell(subshell), redirects: [{ item: Heredoc(open) }] }):
				Assert.equals('AFTER', open.target);
				switch subshell.body.first.first.first {
					case Compound({ block: Group({ end: Newline(lineBreak) }) }):
						Assert.same(['INNER'], lineBreak.bodies.map(body -> body.delimiter));
					case _: Assert.fail('expected the inner heredoc at the group terminator');
				}
			case _:
				Assert.fail('expected a subshell with a trailing heredoc');
		}
	}

	private function assertRoundTrip(source: String): ShellList {
		final fast: ShellList = ShellListParser.parse(source);
		Assert.equals(source, ShellListWriter.write(fast, ShellWordFormat.WRITE_OPTIONS));
		final tolerant = ShellListRecovery.read(source); // noqa: explicit-local-type
		Assert.equals(0, tolerant.errors.length);
		Assert.equals(0, tolerant.span.from);
		Assert.equals(source.length, tolerant.span.to);
		Assert.equals(source, ShellListWriter.write(cast tolerant.value, ShellWordFormat.WRITE_OPTIONS));
		return fast;
	}

}
