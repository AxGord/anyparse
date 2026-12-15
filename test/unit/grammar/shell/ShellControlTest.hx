package unit.grammar.shell;

/** The generated list entries preserve shell control structure and source spelling. */
@:nullSafety(Strict) final class ShellControlTest extends Test {

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-IF')
	public function testIfBranchesAreNestedCommands(): Void {
		final source: String = 'i\\\nf (ready) th\\\nen while tick; do :; done | sink\r\nelif false; then { echo else; }\r\n'
			+ 'elif also_false; then :;\r\nelse if ifconfig; then echo fi done; fi\r\nf\\\ni 2>log';
		for (list in roundTrip(source)) switch list.body?.first.first.first {
			case Compound({ block: If(command), redirects: [{ item: Redirected(redirect) }] }):
				Assert.equals('i\\\nf', (command.keyword: String));
				Assert.equals(2, command.elifs.length);
				Assert.equals('2', redirect.descriptor);
				Assert.isTrue(command.branch.condition.body.first.first.first.match(Compound({ block: Subshell(_) })));
				final branch = command.branch.body.body.first.first; // noqa: explicit-local-type
				Assert.isTrue(branch.first.match(Compound({ block: While(_) })));
				Assert.isTrue(branch.rest[0].next.match(Simple(_)));
				Assert.isTrue(command.elifs[0].branch.body.body.first.first.first.match(Compound({ block: Group(_) })));
				switch command.tail {
					case Else({ body: { body: { first: { first: { first: Compound({ block: If(inner) }) } } } } }):
						Assert.isTrue(inner.branch.condition.body.first.first.first.match(Simple(_)));
						switch inner.branch.body.body.first.first.first {
							case Simple({ command: Invoked(invocation) }): Assert.equals(2, invocation.arguments.length);
							case _: Assert.fail('expected reserved words as ordinary arguments');
						}
					case _: Assert.fail('expected an if inside the else branch');
				}
			case _:
				Assert.fail('expected a redirected if command');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-WHILE')
	public function testWhileDrainsConditionHeredocs(): Void {
		final source: String = 'while cat <<END\nthen do done ;;\nEND\ndo\n  (echo done)\ndone';
		for (list in roundTrip(source)) switch list.body?.first.first.first {
			case Compound({ block: While(command) }):
				switch command.loop.condition.body.end {
					case Separated(Newline(lineBreak)):
						Assert.same(['END'], lineBreak.bodies.map(body -> body.delimiter));
					case _:
						Assert.fail('expected the condition newline to drain the heredoc');
				}
				Assert.isTrue(command.loop.body.body.body.first.first.first.match(Compound({ block: Subshell(_) })));
			case _:
				Assert.fail('expected a while command');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-UNTIL')
	public function testUntilIsACompoundPipelineStage(): Void {
		for (list in roundTrip('input | until check || ready; do { echo retry; } done >>log')) switch list.body?.first.first.rest[0].next {
			case Compound({ block: Until(command), redirects: [{ item: Redirected(redirect) }] }):
				Assert.equals(1, command.loop.condition.body.first.rest.length);
				Assert.isTrue(command.loop.body.body.body.first.first.first.match(Compound({ block: Group(_) })));
				Assert.equals('>>', redirect.token);
			case _:
				Assert.fail('expected a redirected until command on the right of the pipe');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-FOR')
	public function testForWordAndArithmeticHeaders(): Void {
		final source: String = 'for item \\\r\nin \'a b\' "$$@" do; do printf \'%s\' "$$item"; done\nfor item; do :; done\nfor x in; do :; '
			+ 'done\nfor (( i = ( 1 + (2) ); i < 9; i += $${step:-2} )); do (printf \'%s\' "$$i") done\nfor ((;;)) { break; }';
		for (list in roundTrip(source)) {
			switch list.body?.first.first.first {
				case Compound({ block: For({ form: Words({ header: Explicit(words) }) }) }):
					Assert.equals(3, words.words.length);
				case _:
					Assert.fail('expected the explicit word header');
			}
			Assert.isTrue(list.body?.rest[0].next.first.first.match(Compound({ block: For({ form: Words({ header: Implicit(_) }) }) })));
			switch list.body?.rest[1].next.first.first {
				case Compound({ block: For({ form: Words({ header: Explicit(words) }) }) }):
					Assert.equals(0, words.words.length);
				case _:
					Assert.fail('expected an empty explicit word header');
			}
			switch list.body?.rest[2].next.first.first {
				case Compound({ block: For({ form: Arithmetic(loop) }) }):
					Assert.isTrue(loop.initializer[1].match(Parenthesized(_)));
					Assert.isTrue(loop.condition.length > 0);
					Assert.isTrue(loop.update[1].match(Expanded(_)));
					Assert.isTrue(loop.body.match(Do(_)));
				case _:
					Assert.fail('expected arithmetic clauses and a do group');
			}
			switch list.body?.rest[3].next.first.first {
				case Compound({ block: For({ form: Arithmetic(loop) }) }):
					Assert.same([0, 0, 0], [loop.initializer.length, loop.condition.length, loop.update.length]);
					Assert.isTrue(loop.body.match(Braced(_)));
				case _:
					Assert.fail('expected empty arithmetic clauses and a brace group');
			}
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-SELECT')
	public function testSelectReusesWordLoopHeader(): Void {
		for (list in roundTrip("select answer\nin yes no; do echo \"$answer\"; done | sink")) switch list.body?.first.first.first {
			case Compound({ block: Select({ loop: { header: Explicit(words) } }) }):
				Assert.equals(2, words.words.length);
				Assert.equals(1, list.body?.first.first.rest.length);
			case _:
				Assert.fail('expected a select command with explicit words');
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-CASE')
	public function testCaseArmsKeepPatternsTerminatorsAndHeredocs(): Void {
		final source: String = "case \"$x\" in\r\n (a | 'b)')\tcat <<'DOC'\r\nthen fi ;; esac\r\nDOC\r\n"
			+ " ;;&\r\n c) ;&\r\n d) ;;\r\n (esac) echo done;\\\n;\r\n *) (printf '%s' esac)\t es\\\nac\ncase empty in esac";
		for (list in roundTrip(source)) {
			switch list.body?.first.first.first {
				case Compound({ block: Case(command) }):
					Assert.equals(5, command.arms.length);
					final first = command.arms[0]; // noqa: explicit-local-type
					Assert.equals('(', (first.open: String));
					Assert.equals(1, first.patterns.rest.length);
					switch first.contents {
						case Commands({ body: { end: Separated(Newline(lineBreak)) }, end: Terminated(end) }):
							Assert.same(['DOC'], lineBreak.bodies.map(body -> body.delimiter));
							Assert.equals(';;&', (end.token: String));
						case _:
							Assert.fail('expected a heredoc before the retest terminator');
					}
					switch [command.arms[1].contents, command.arms[2].contents] {
						case [Empty(Terminated(next)), Empty(Terminated(stop))]:
							Assert.equals(';&', (next.token: String));
							Assert.equals(';;', (stop.token: String));
						case _:
							Assert.fail('expected empty arms with their own terminators');
					}
					switch command.arms[3].contents {
						case Commands({ body: { end: AtCaseTerminator(_) }, end: Terminated(end) }):
							Assert.equals(';\\\n;', (end.token: String));
						case _:
							Assert.fail('expected a parenthesized esac arm with its own continued terminator');
					}
					Assert.isTrue(command.arms[4].contents.match(Commands({ end: Final(_) })));
				case _:
					Assert.fail('expected a case command');
			}
			switch list.body?.rest[0].next.first.first {
				case Compound({ block: Case(command) }):
					Assert.equals(0, command.arms.length);
				case _:
					Assert.fail('expected a case command with no arms');
			}
		}
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-BRACE-LOOP')
	public function testForAndSelectAcceptBraceBodies(): Void {
		for (list in roundTrip('for x in a; { :; }'))
			Assert.isTrue(list.body?.first.first.first.match(Compound({ block: For({ form: Words({ body: Braced(_) }) }) })));
		for (list in roundTrip('select x in a; { break; }'))
			Assert.isTrue(list.body?.first.first.first.match(Compound({ block: Select({ loop: { body: Braced(_) } }) })));
	}

	@:pin('control')
	@:killer('M-SHELL-CONTROL-LOSES-ARITHMETIC-OPEN-CONTINUATION')
	public function testArithmeticForKeepsContinuedOpeningDelimiter(): Void {
		final open: String = '(\\\n(';
		for (list in roundTrip('for $open;;)); do :; done')) switch list.body?.first.first.first {
			case Compound({ block: For({ form: Arithmetic(loop) }) }):
				Assert.equals(open, (loop.open: String));
				Assert.same([0, 0, 0], [loop.initializer.length, loop.condition.length, loop.update.length]);
				Assert.isTrue(loop.body.match(Do(_)));
			case _:
				Assert.fail('expected an arithmetic for with a continued opening delimiter');
		}
	}

	private function roundTrip(source: String): Array<ShellList> {
		final fast: ShellList = ShellListParser.parse(source);
		Assert.equals(source, ShellListWriter.write(fast, ShellWordFormat.WRITE_OPTIONS));
		final tolerant = ShellListRecovery.read(source); // noqa: explicit-local-type
		Assert.equals(0, tolerant.errors.length);
		Assert.equals(0, tolerant.span.from);
		Assert.equals(source.length, tolerant.span.to);
		final recovered: ShellList = cast tolerant.value;
		Assert.equals(source, ShellListWriter.write(recovered, ShellWordFormat.WRITE_OPTIONS));
		return [fast, recovered];
	}

}
