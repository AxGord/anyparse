package unit.grammar.shell;

@:nullSafety(Strict) final class ShellGateCorpusTest extends Test {

	private static final GATE_SHELL: Array<String> = [
		'first &&>(make output)',
		"find 'a;b' x | count -1 && print y # tail",
		'a|&b||c&d;(e)\nf\r\tg',
		'word#suffix # comment\nnext',
		'',
		';;()|# comment',
		'| a || ; | b | \n',
		'> out | < in | <(make input) | done',
		'>(consume output)',
		"print '' \"\" a''b 'c d'e",
		'print a\\ b\\;c joined\\\nword',
		'print \\',
		"print 'a|b' next",
		"print 'unfinished",
		'print before`make item`after `unfinished',
		"print \"$NAME\"",
		"print \"$(make item)\" `make other` 2>&1",
		'print \"pre`make item`post\" \"a; b\"tail',
		"print \"\\\"\\\\\\$\\`\\q\\\nz\"",
		'print \"unfinished\\',
		"print $(make \"prefix ) suffix\" after)end",
		"print pre$(make (one) ')' \"\\\")\" \\))post",
		"print $((1 + (2))) \"$((3 + 4))\" end",
		"print $(",
		"print $(make item",
		"print $(make 'item",
		"print $(make \"item",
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
		'read <<EOF > out\nignored | body\nEOF\nnext',
		"read <<'ONE' <<-TWO\nskip ONE\nONE\n\tskip TWO\n\tTWO\r\nnext",
		'read <<EOF\nEOF',
		'read <<EOF\nunfinished'
	];

	private static final GATE_SEARCH: Array<String> = [
		'grep -n x \"/tmp/wf-hxq-gate-fixture/scratch/task.output\"',
		"grep -rn --include='*.yaml' --include='*.md' -e 'x' .claude/workflows/",
		"grep -rn --include='*.sh' --include='*.ts' -e 'settings.json' ."
	];

	private static final ENGINE: Array<String> = [
		'grep -rn foo src',
		'grep -rn foo .',
		'grep -R foo',
		'grep --recursive foo src',
		'rg foo',
		'rg foo src',
		'rg foo src/A.hx',
		'ag foo src',
		'ack foo src',
		'grep foo src/A.hx',
		"egrep 'a|b' src/A.hx",
		'grep -n foo src/A.hx src/B.hx',
		'grep foo src/*.hx',
		'grep foo src/A.hx | head',
		'grep -e foo src/A.hx',
		'git grep foo -- src',
		'git -C . grep -n foo',
		'rtk grep foo src/A.hx',
		'/usr/bin/grep foo src/A.hx',
		'cd src && grep foo A.hx',
		"F=src/A.hx; grep foo $F",
		"bash -c 'grep foo src/A.hx'",
		"echo \"$(grep foo src/A.hx)\"",
		'echo `grep foo src/A.hx`',
		'ls; grep foo src/A.hx',
		"grep -rn foo --include='*.hx' src",
		"rg -g '*.hx' foo",
		'rg -t haxe foo',
		'grep foo docs/notes.md',
		'grep -rn foo docs',
		"grep -rn foo --include='*.md' .",
		'grep -rn foo --include=*.md --include=*.txt src',
		"grep -rn foo --exclude='*.hx' --exclude='*.json' .",
		'grep -rn foo --exclude=*.hx src',
		"rg -g '*.md' foo",
		"rg -g '!*.hx' -g '!*.json' foo",
		'rg -t md foo',
		'rg -T haxe -T json foo',
		'rg --files src',
		"git grep foo -- ':!*.hx' ':!*.json'",
		'grep foo',
		'echo foo | grep foo',
		'grep foo /nonexistent/x.hx',
		"grep -E '\\.hx$' src/note.txt",
		'grep foo src/A.hx.diff',
		'grep foo build.hxml',
		'grep foo /tmp/wf-hxq-gate-fixture/elsewhere/Scratch.hx',
		'grep -rn foo /tmp/wf-hxq-gate-fixture/elsewhere',
		'grep -n foo /tmp/wf-hxq-gate-fixture/proj-logs/keyon-diff.txt',
		"echo 'grep foo src/A.hx'",
		"hxq rewrite 'we grep the tree' src/A.hx",
		"grep -rn foo --include='*.md' data docs",
		"rg -g '*.md' foo data",
		'rg -t md foo data',
		'grep -rn foo data',
		"grep -rn foo --include='*.json' .",
		'rg -t json foo',
		"grep -n '{' /tmp/wf-hxq-gate-fixture/proj-logs/keyon-diff.txt",
		"grep -n '[' /tmp/wf-hxq-gate-fixture/proj-logs/keyon-diff.txt",
		"grep -n '{' /tmp/wf-hxq-gate-fixture/proj-logs/arms.json",
		"grep -rn '{' /tmp/wf-hxq-gate-fixture/proj-logs",
		"cd /tmp/wf-hxq-gate-fixture/proj-logs && grep -n '[' keyon-diff.txt",
		'grep foo out-logs/Dump.hx',
		'cat out-logs/Dump.hx',
		'sed -n 1p out-logs/Dump.hx',
		'grep foo out-logs/rec.json',
		'grep -rn foo out-logs',
		'cd out-logs && grep foo Dump.hx rec.json',
		'grep foo data/conf.json',
		'grep -n foo data/*.json',
		'rg foo data/conf.json',
		'cd data && grep foo conf.json',
		'sed -n 1,20p src/A.hx',
		"sed -n '5p' src/A.hx",
		'cat src/A.hx',
		'cat -n src/A.hx',
		'head -5 src/A.hx',
		'tail -n 20 src/A.hx',
		"awk 'NR>=3 && NR<=9 {print}' src/A.hx",
		'nl src/A.hx',
		'less src/A.hx',
		'bat src/A.hx',
		'rtk read src/A.hx',
		'cat < src/A.hx',
		'cat src/A.hx | head',
		'cat src/*.hx',
		'cat src/A.hx:12',
		'ls && cat src/A.hx',
		'sed -n 1p src/A.hx; echo done',
		'cd src && cat A.hx',
		"F=src/A.hx; sed -n 1p $F",
		"for f in src/A.hx src/B.hx; do sed -n 1p $f; done",
		"for f in src/*.hx; do cat $f; done",
		"ls src/A.hx | while read f; do cat \"$f\"; done",
		"while read f; do sed -n 1p \"$f\"; done < src/A.hx",
		"sh -c 'cat src/A.hx'",
		"echo $(cat src/A.hx)",
		"find src -name '*.hx' -exec cat {} \\;",
		"find src -name '*.hx' -exec sed -n 1,5p {} +",
		"find src -name '*.hx' | xargs cat",
		'find . -name A.hx | xargs head -5',
		"find src -name '*.hx' | xargs grep foo",
		'echo src/A.hx | xargs cat',
		'cat docs/notes.md',
		'git diff src/A.hx | head',
		'git -C . show HEAD:src/A.hx | sed -n 1,5p',
		'git log -p src/A.hx | head -40',
		"find src -name '*.hx' | head",
		'ls src/*.hx | head',
		"find src -name '*.hx'",
		'cat /tmp/wf-hxq-gate-fixture/elsewhere/Scratch.hx',
		'cat /tmp/wf-hxq-gate-fixture/proj-logs/keyon-diff.txt',
		'cat src/A.hx.diff',
		'cat build.hxml',
		'sed -n 1p src/note.txt',
		'cat src/Missing.hx',
		"cat > src/New.hx <<'EOF'\nclass New {}\nEOF",
		'cat <<EOF\nsed -n 1p src/A.hx\nEOF',
		"echo 'cat src/A.hx'",
		'hxq show src/A.hx --range 1:5',
		"hxq show src/A.hx --select 'FnMember:x'",
		"for f in docs/notes.md; do cat $f; done",
		'ls src | head',
		'hxq refs Foo src/A.hx | head -5',
		'hxq ast src/A.hx | tail -20',
		'hxq refs Foo src | grep Bar',
		"grep -n 'some text' src/A.hx # HXQ_OK:prose",
		"grep -rn 'some text' src # HXQ_OK:prose",
		'grep -n foo data/conf.json # HXQ_OK:prose',
		'sed -n 1,5p src/A.hx # HXQ_OK:prose',
		'cat src/A.hx # HXQ_OK:prose',
		'grep foo src/Skip.hx # HXQ_OK',
		'cat src/Skip.hx # HXQ_OK',
		'grep foo src/A.hx # HXQ_OK',
		'grep foo src/A.hx src/Skip.hx # HXQ_OK',
		'grep -rn foo src # HXQ_OK',
		'grep foo src/*.hx # HXQ_OK',
		"find src -name '*.hx' -exec cat {} \\; # HXQ_OK",
		'echo ok # grep foo src/A.hx',
		'sed -n 1p src/A.hx',
		'hxq refs Foo src/A.hx | head',
		'ls -la && git status',
		'grep foo /tmp/wf-hxq-gate-fixture/main/data/conf.json',
		"grep 'a;b' x | head -1 && cat y # tail",
		'cat <<EOF > out\nsed -n 1p A.hx\nEOF\n',
		"echo \"$(grep x A.hx)\" `cat B.hx` 2>&1",
		'hxq refs Foo src/A.hx | head -3'
	];

	@:pin('control')
	@:killer('M-SHELL-GATE-CORPUS-DROPS-FD-DUPLICATION')
	@:killer('M-SHELL-GATE-STRAY-EMPTY-SUBSHELL')
	@:killer('M-SHELL-GATE-EOF-REQUIRES-CLOSER')
	public function testGateCommandsRoundTrip(): Void {
		for (source in GATE_SHELL.concat(GATE_SEARCH).concat(ENGINE)) try {
			switch source {
				case "print 'unfinished":
					ShellListAssertions.roundTrip(source, ["'"]);
				case 'print before`make item`after `unfinished':
					ShellListAssertions.roundTrip(source, ['`']);
				case 'print "unfinished\\':
					ShellListAssertions.roundTrip(source, ['"']);
				case "print $(", "print $(make item":
					ShellListAssertions.roundTrip(source, [')']);
				case "print $(make 'item":
					ShellListAssertions.roundTrip(source, ["'", ')']);
				case "print $(make \"item":
					ShellListAssertions.roundTrip(source, ['"', ')']);
				case 'read <<EOF\nunfinished':
					ShellListAssertions.roundTrip(source, ['EOF'], 'read <<EOF\n'.length);
				case _:
					ShellListAssertions.roundTrip(source);
			}
		} catch (exception: ParseError) {
			Assert.fail('Rejected "$source" at ${exception.span.from}: ${exception.message}');
		}
		for (source in [
			"print 'unfinished'",
			'print before`make item`after `unfinished`',
			"print $()",
			"print $(make item)",
			"print $(make 'item')",
			"print $(make \"item\")"
		]) ShellListAssertions.roundTrip(source);
	}

}
