package unit.cli;

import anyparse.grammar.json.JsonNative;
import anyparse.grammar.json.JValue;
import anyparse.grammar.json.JValueParser;
import anyparse.grammar.json.JValueTools;
import anyparse.query.cli.BatchAnswer;
import anyparse.query.cli.BatchRun;
#if nodejs
import js.node.Fs as NodeFs;
#end
import anyparse.query.cli.command.GateHookCommand;
import anyparse.query.format.json.GateHookWire;
import haxe.DynamicAccess;
import haxe.io.Path;
import sys.FileSystem;
import sys.io.File;

using anyparse.util.Groups;
using StringTools;

/** Pins the observable Claude hook responses over a real directory layout. */
final class GateHookCliTest extends Test {

	@:pin('control')
	@:killer('M-GATE-HOOK-PROBE')
	public function testProbeNeedsNeitherStdinNorGrammar(): Void {
		#if nodejs
		final answer: BatchAnswer = BatchRun.answer(
			{ argv: ['gate-hook', '--lang-default', 'bogus', '--probe'], cwd: Sys.getCwd(), stdin: '{' }
		);
		Assert.equals(0, answer.status);
		Assert.equals('apq gate-hook\n', answer.out);
		Assert.equals('', answer.err);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-FAIL-OPEN')
	@:killer('M-GATE-HOOK-STRICT-JSON')
	public function testMalformedInputFailsOpenOnOneLine(): Void {
		#if nodejs
		for (stdin in ['{', '{"tool_name":"Bash","tool_input":{"command":"ls"},}', 'null']) {
			final answer: BatchAnswer = BatchRun.answer({ argv: ['gate-hook'], cwd: Sys.getCwd(), stdin: stdin });
			Assert.equals(0, answer.status);
			Assert.equals('', answer.out);
			Assert.isTrue(answer.err.startsWith('apq-gate: '));
			Assert.equals(1, answer.err.trim().split('\n').length);
			Assert.isTrue(answer.err.contains('the call passes as is'));
		}
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-ARG-ERROR')
	public function testUnknownOptionFailsOpen(): Void {
		#if nodejs
		final answer: BatchAnswer = BatchRun.answer({ argv: ['gate-hook', '--bad'], cwd: Sys.getCwd() });
		Assert.equals(0, answer.status);
		Assert.equals('', answer.out);
		Assert.isTrue(answer.err.contains('unknown option "--bad"'));
		Assert.equals(1, answer.err.trim().split('\n').length);
		for (flags in [['--lang'], ['--lang-default', '--probe']]) {
			final missing: BatchAnswer = BatchRun.answer({ argv: ['gate-hook'].concat(flags), cwd: Sys.getCwd() });
			Assert.equals(0, missing.status);
			Assert.equals('', missing.out);
			Assert.isTrue(missing.err.contains('missing language option value'));
		}
		final help: BatchAnswer = BatchRun.answer({ argv: ['gate-hook', '-h'], cwd: Sys.getCwd(), stdin: '{' });
		Assert.equals(0, help.status);
		Assert.isTrue(help.out.startsWith('Usage: apq gate-hook'));
		Assert.equals('', help.err);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-SEARCH')
	@:killer('M-GATE-HOOK-WRAPPED-COMMAND')
	@:killer('M-GATE-HOOK-XARGS-GLOB')
	public function testBashSearchesThatReachHaxe(): Void {
		withProject(root -> for (command in [
			'grep -rn foo src',
			'grep -rn foo .',
			'grep -R foo',
			'> out-logs/grep.output | grep -R foo',
			'grep --recursive foo src',
			'rg foo',
			'rg foo src',
			'rg foo src/A.hx',
			'ag foo src',
			'ack foo src',
			'grep foo src/A.hx',
			'grep --color foo src/A.hx',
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
			"bash -lc 'grep foo src/A.hx'",
			"eval 'grep foo' 'src/A.hx'",
			'env -i FIXTURE=1 command -- /usr/bin/grep foo src/A.hx',
			'git -c color.ui=false -C . grep foo -- src',
			'git --no-pager grep foo src/A.hx',
			'printf "" | xargs rg foo',
			'echo src/* | xargs grep foo',
			'echo "$(grep foo src/A.hx)"',
			'echo `grep foo src/A.hx`',
			'ls; grep foo src/A.hx',
			"grep -rn foo --include='*.hx' src",
			"rg -g '*.hx' foo",
			'rg -t haxe foo'
		]) deny(bash(root, command), 'apq refs', command));
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-INCLUDE')
	public function testSearchFiltersAlsoRestrictJsonReach(): Void {
		withProject(root -> {
			for (command in [
				'grep foo fixture-docs/notes.md',
				'grep -rn foo fixture-docs',
				"grep -rn foo --include='*.md' .",
				"grep -rn foo --include='*.md' data fixture-docs",
				"grep -rn --include='*.yaml' --include='*.md' -e 'x' .claude/workflows/",
				"grep -rn --include='*.sh' --include='*.ts' -e 'settings.json' .",
				'grep -rn foo --include=*.md --include=*.txt src',
				"grep -rn foo --exclude='*.hx' --exclude='*.json' .",
				'grep -rn foo --exclude=*.hx src',
				"rg -g '*.md' foo data",
				"rg -g '!*.hx' -g '!*.json' foo",
				'rg -t md foo data',
				'rg -T haxe -T json foo',
				'rg --files src',
				"git grep foo -- ':!*.hx' ':!*.json'",
				'grep foo',
				'echo foo | grep foo',
				'echo foo | grep -R foo',
				'echo foo | > out-logs/grep.output | grep -R foo',
				'grep foo /nonexistent/x.hx',
				"grep -E '\\.hx$' src/note.txt",
				'grep foo src/A.hx.diff',
				'grep foo build.hxml',
				"echo 'grep foo src/A.hx'",
				"hxq rewrite 'we grep the tree' src/A.hx"
			]) Assert.equals('', bash(root, command), command);
			for (command in [
				'grep -rn foo data',
				"grep -rn foo --include='*.json' .",
				"grep -rn -e 'src/A.hx' data",
				'rg -t json foo'
			]) deny(bash(root, command), 'apq get', command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-JSON')
	public function testProjectJsonAndLinkedCheckout(): Void {
		withProject(root -> {
			for (command in [
				'grep foo data/conf.json',
				'grep -n foo data/*.json',
				'rg foo data/conf.json',
				'cd data && grep foo conf.json'
			]) deny(bash(root, command), 'apq get', command);
			final gitDir: String = Path.join([root, '.git', 'worktrees', 'linked']);
			FileSystem.createDirectory(gitDir);
			final worktree: String = CliFixture.writeTree('gate_linked', [
				{ name: '.git', source: 'gitdir: $gitDir\n' },
				{ name: 'src/A.hx', source: 'class A {}' }
			]);
			CliFixture.always(CliFixture.removeDir.bind(worktree), () -> {
				deny(bash(worktree, 'grep foo "$root/data/conf.json"'), 'apq get', 'linked checkout JSON');
				deny(bash(worktree, 'cat src/A.hx'), 'apq show', 'worktree-relative Haxe');
				deny(bash(worktree, 'printf text > src/New.hx'), 'apq patch', 'worktree-relative write');
				deny(bash(worktree, 'cd src && printf text > New.hx'), 'apq patch', 'worktree write after cd');
				deny(bash(root, 'printf text > "$worktree/src/New.hx"'), 'apq patch', 'write from main to linked checkout');
			});
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-VIEW')
	@:killer('M-GATE-HOOK-VIEW-OPERAND')
	@:killer('M-GATE-HOOK-FIND-EXECDIR')
	@:killer('M-GATE-HOOK-XARGS-OPTIONS')
	public function testReadersFindPathsWithoutOpeningThem(): Void {
		withProject(root -> {
			for (command in [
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
				"echo src/A.hx | while read f; do cat $f; done",
				'ls src/A.hx | while read f; do cat "$$f"; done',
				'while read f; do sed -n 1p "$$f"; done < src/A.hx',
				"sh -c 'cat src/A.hx'",
				'echo $(cat src/A.hx)',
				'echo src/A.hx | xargs cat'
			]) deny(bash(root, command), 'apq show', command);
			final std: Null<String> = anyparse.query.StdResolver.stdDir();
			if (std != null) deny(bash(root, 'cat "$std/Std.hx"'), 'apq show', 'Haxe standard library');
			for (command in [
				"find src -name '*.hx' -exec cat {} \\;",
				"find src -name '*.hx' -exec sed -n 1,5p {} +",
				"find src -name '*.hx' -execdir cat {} \\;",
				"find -name '*.hx' -exec grep foo {} +",
				"find src -name '*.hx' | xargs -n 1 -0 cat",
				"find src -name '*.hx' | xargs -I '{}' cat '{}'",
				"find src -name '*.hx' | xargs cat",
				'find . -name A.hx | xargs head -5',
				"find src -name '*.hx' | xargs grep foo"
			]) deny(bash(root, command), 'apq refs', command);
		});
	}

	@:pin('control')
	@:killer('M-SHELL-HEREDOC-KEEPS-DELIMITER-QUOTES')
	public function testQuotedTextAndHeredocsAreData(): Void {
		withProject(root -> for (command in [
			'cat fixture-docs/notes.md',
			'git diff src/A.hx | head',
			'git -C . show HEAD:src/A.hx | sed -n 1,5p',
			'git log -p src/A.hx | head -40',
			"find src -name '*.hx' | head",
			'ls src/*.hx | head',
			"find src -name '*.hx'",
			'cat src/A.hx.diff',
			'cat build.hxml',
			'sed -n 1p src/note.txt',
			'cat src/Missing.hx',
			"cat > out-logs/New.hx <<'EOF'\nclass New {}\nEOF",
			'cat <<EOF\nsed -n 1p src/A.hx\nEOF',
			"echo 'cat src/A.hx'",
			'echo ok # grep foo src/A.hx',
			'hxq show src/A.hx --range 1:5',
			"hxq show src/A.hx --select 'FnMember:x'",
			"for f in fixture-docs/notes.md; do cat $f; done",
			'ls src | head'
		]) Assert.equals('', bash(root, command), command));
		withProject(root ->
			deny(bash(root, "cat <<'EOF'\ncat src/Skip.hx\nEOF\ncat src/A.hx"), 'apq show', 'command after a quoted heredoc delimiter')
		);
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-SCRATCH')
	public function testScratchOutputIsOutsideTheGate(): Void {
		withProject(root -> {
			for (command in [
				'cat out-logs/Dump.hx',
				'grep foo out-logs/rec.json',
				"grep -n '[' out-logs/rec.json",
				'cd out-logs && grep -n foo rec.json',
				'grep -rn foo out-logs'
			]) Assert.equals('', bash(root, command), command);
			final temp: String = FileSystem.isDirectory('/private/tmp') ? '/private/tmp' : '/tmp';
			final scratch: String = '$temp/anyparse-gate-hook-${Sys.time()}';
			FileSystem.createDirectory(scratch);
			CliFixture.always(CliFixture.removeDir.bind(scratch), () -> {
				FileSystem.createDirectory('$scratch/tasks');
				File.saveContent('$scratch/tasks/gate.output', 'apq lint: 0 errors');
				File.saveContent('$scratch/output.json', '{}');
				Assert.equals('', bash(root, 'grep -q \'apq lint:\' $scratch/tasks/gate.output'));
				File.saveContent('$scratch/Scratch.hx', 'class Scratch {}');
				for (command in [
					'grep -n "{" "$scratch/output.json"', 'grep foo "$scratch/Scratch.hx"',
					         'cat "$scratch/Scratch.hx"',        'grep -rn foo "$scratch"'
				]) Assert.equals('', bash(root, command), command);
			});
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-LOCAL-WRITES')
	@:killer('M-GATE-HOOK-LOCAL-REDIRECT')
	public function testProjectShellWriteGuidance(): Void {
		withProject(root -> {
			for (command in [
				'printf text > src/New.hx',
				'printf text >> src/New.hx',
				'printf text >| "src/New Name.hx"',
				'> src/New.hx',
				"cat > src/New.hx <<'EOF'\nclass New {}\nEOF",
				'cp fixture-docs/notes.md src/New.hx',
				'mv fixture-docs/notes.md src/New.hx',
				'install fixture-docs/notes.md src/New.hx',
				'ln fixture-docs/notes.md src/New.hx',
				'rsync fixture-docs/notes.md src/New.hx',
				'ditto fixture-docs/notes.md src/New.hx',
				'printf text | tee out-logs/Copy.hx src/New.hx',
				"sed -i '' -e 's/A/B/' src/A.hx",
				"sed -Ei 's/A/B/' src/A.hx",
				"sed --in-place=.bak -e 's/A/B/' src/A.hx",
				"sed --in-place --expression='s/A/B/' src/A.hx",
				"sed -i -e 's/A/B/' -- src/A.hx",
				"perl -pi -e 's/A/B/' src/A.hx",
				"perl -pi -E 'say' src/A.hx",
				'perl -pi -Esay src/A.hx',
				"ruby -ni -e 'print' src/A.hx",
				'cd src && cd ../data && printf text > New.hx',
				'cd src && printf text > New.hx && cd ../out-logs',
				'printf text > src/New.hx # HXQ_OK:prose'
			]) {
				final output: String = bash(root, command);
				deny(output, 'shell write to a project .hx', command);
				deny(output, "apq patch <path> --select '<selector>' - --write <<'PATCH'\n<old text>\n====\n<new text>\nPATCH", command);
				deny(output, 'Apply lint autofixes with apq lint <path> --fix', command);
				deny(output, 'apq new <path> --raw - --write', command);
			}
			deny(bash(root, "sed -n '1p' src/A.hx"), 'apq show', 'read-only sed');
			deny(bash(root, 'sed -f -i src/A.hx'), 'apq show', 'sed option value named -i');
			deny(bash(root, "sed -n '1p' -- -i src/A.hx"), 'apq show', 'sed operand named -i');
			deny(bash(root, 'sed -i -f src/A.hx fixture-docs/notes.md'), 'apq show', 'sed script file is a read');
			for (command in [
				'cp src/A.hx out-logs/Copy.hx',
				'cp src/A.hx data/copy.txt',
				'printf "> src/New.hx"',
				'printf text > data/output.txt',
				'printf text > /external-gate-fixture/New.hx',
				"sed -i '' 'r src/A.hx' fixture-docs/notes.md",
				"perl -ne 'print' src/A.hx",
				"perl -I -i -ne 'print' src/A.hx",
				'perl -pi src/A.hx fixture-docs/notes.md',
				"ruby -ne 'puts' src/A.hx",
				"ruby -ne 'puts' -- -i src/A.hx",
				'ruby -ni src/A.hx fixture-docs/notes.md',
				'ruby -ni -E UTF-8 src/A.hx fixture-docs/notes.md',
				'ruby -ni -EUTF-8 src/A.hx fixture-docs/notes.md',
				"ruby -r -i -ne 'puts' src/A.hx"
			]) Assert.equals('', bash(root, command), command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-LOCAL-SCRATCH')
	public function testShellWritesToScratchAndReviewProbesPass(): Void {
		withProject(root -> {
			final probe: String = '$root-logs/review-probe';
			FileSystem.createDirectory(probe);
			CliFixture.always(CliFixture.removeDir.bind('$root-logs'), () -> {
				for (command in [
					'printf text > /tmp/anyparse-gate-hook-New.hx',
					'printf text > /private/tmp/anyparse-gate-hook-New.hx',
					'printf text > out-logs/New.hx',
					'cd src && cd ../out-logs && printf text > New.hx',
					'cd src && cd /tmp && printf text > anyparse-gate-hook-New.hx',
					'cp fixture-docs/notes.md out-logs/New.hx',
					'printf text | tee out-logs/New.hx',
					"sed -i '' -e 's/A/B/' out-logs/Dump.hx",
					'cd "$root-logs" && cd review-probe && printf text > New.hx',
					'cat > "$probe/New.hx" <<\'EOF\'\nclass New {}\nEOF',
					'hxq new "$probe/New.hx" --raw - --write <<\'EOF\'\nclass New {}\nEOF'
				]) Assert.equals('', bash(root, command), command);
				if (FileSystem.isDirectory('/private/tmp'))
					Assert.equals('', bash(root, 'cd /private && cd tmp && printf text > anyparse-gate-hook-New.hx'));
			});
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-LOCAL-FEED')
	@:killer('M-GATE-HOOK-LOCAL-PIPE')
	public function testRawNewInputSources(): Void {
		withProject(root -> {
			for (command in [
				'hxq new src/New.hx --raw - < fixture-docs/notes.md',
				'cat fixture-docs/notes.md | hxq new src/New.hx --raw -',
				'cat fixture-docs/notes.md |\nhxq new src/New.hx --raw -',
				"printf '%s' \"$(cat fixture-docs/notes.md)\" | hxq new src/New.hx --raw -",
				'apq new src/New.hx --raw - < <(cat fixture-docs/notes.md)',
				'hxq new src/New.hx --raw <(cat fixture-docs/notes.md)',
				"hxq new src/New.hx --raw \"$(cat fixture-docs/notes.md)\""
			]) deny(bash(root, command), 'file, pipe or substitution feed to raw apq new', command);
			for (command in [
				"hxq new src/New.hx --raw - <<<'class New {}'",
				"hxq new src/New.hx --raw - <<'EOF'\nclass New {}\nEOF",
				"printf '%s' 'class New {}' | hxq new src/New.hx --raw -",
				"printf '%s' 'class New {}' |\nhxq new src/New.hx --raw -",
				"echo 'class New {}' | hxq new src/New.hx --raw -",
				'hxq new src/New.hx < fixture-docs/notes.md',
				'printf new --raw < fixture-docs/notes.md',
				'hxq show fixture-docs/notes.md --raw < fixture-docs/notes.md'
			]) Assert.equals('', bash(root, command), command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-LOCAL-PROXY')
	public function testRtkProxyAndUnrelatedCalls(): Void {
		withProject(root -> {
			deny(bash(root, 'rtk proxy cat src/A.hx'), 'apq show', 'proxy cat');
			Assert.equals('', bash(root, 'rtk proxy git diff src/A.hx'));
			Assert.equals('', bash(root, 'rtk proxy cat out-logs/Dump.hx'));
			final matcher: String = 'pgrep -f worker-job';
			Assert.equals('', bash(root, 'until $matcher; do sleep 1; done'));
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-VERIFY')
	public function testVerifiedEscapeRequiresEveryConcreteSource(): Void {
		withProject(root -> {
			for (command in ['grep foo src/Skip.hx # HXQ_OK', 'cat src/Skip.hx # HXQ_OK']) Assert.equals('', bash(root, command), command);
			for (command in [
				'grep foo src/A.hx # HXQ_OK',
				'grep foo src/A.hx src/Skip.hx # HXQ_OK',
				'grep -rn foo src # HXQ_OK',
				'grep foo src/*.hx # HXQ_OK',
				'cat src/Skip*.hx # HXQ_OK',
				'cat src/Skip*.hx src/Skip.hx # HXQ_OK',
				"find src -name '*.hx' -exec cat {} \\; # HXQ_OK"
			]) deny(bash(root, command), 'verified', command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-PROSE')
	@:killer('M-GATE-HOOK-FIND-PROSE')
	public function testProseEscapeOnlyAppliesToSearch(): Void {
		withProject(root -> {
			for (command in [
				"grep -n 'some text' src/A.hx # HXQ_OK:prose",
				"grep -rn 'some text' src # HXQ_OK:prose",
				'grep -n foo data/conf.json # HXQ_OK:prose'
			]) Assert.equals('', bash(root, command), command);
			for (command in [
				'cat src/A.hx # HXQ_OK:prose',
				'sed -n 1,5p src/A.hx # HXQ_OK:prose',
				"find src -name '*.hx' -exec cat {} + # HXQ_OK:prose"
			]) deny(bash(root, command), 'does not excuse', command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-GREP-TOOL')
	public function testGrepToolUsesReachAndEscapes(): Void {
		withProject(root -> {
			final denied: Array<DynamicAccess<String>> = [
				{ pattern: 'foo', path: 'src' },
				{ pattern: 'foo', path: '$root/src/A.hx' },
				{ pattern: 'foo', glob: '*.hx' },
				{ pattern: 'foo', glob: '**/*.hx', path: 'src' },
				{ pattern: 'foo' },
				{ pattern: 'foo HXQ_OK', path: 'src' },
				{ pattern: 'foo HXQ_OK', path: 'src/A.hx' }
			];
			for (input in denied) deny(grep(root, input), 'apq', JsonNative.stringify(input));
			deny(grep(root, { pattern: 'foo', path: 'data' }), 'apq get', 'Grep JSON reach');
			final passed: Array<DynamicAccess<String>> = [
				{ pattern: 'foo', path: 'fixture-docs' },
				{ pattern: 'foo', glob: '*.md' },
				{ pattern: 'foo', glob: '*.txt', path: 'src' },
				{ pattern: 'foo', type: 'md' },
				{ pattern: 'foo HXQ_OK:prose', path: 'src' },
				{ pattern: 'foo HXQ_OK', path: 'src/Skip.hx' }
			];
			for (input in passed) Assert.equals('', grep(root, input), JsonNative.stringify(input));
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-AVAILABILITY')
	@:killer('M-GATE-HOOK-NO-OUTPUT')
	@:killer('M-GATE-HOOK-GREP-PROSE')
	public function testUnavailableProjectAndUnrelatedCallsPass(): Void {
		withProject(root -> {
			for (command in [
				'grep -rn foo src',
				'cat src/A.hx',
				'sed -n 1p src/A.hx',
				'grep foo data/conf.json',
				"find src -name '*.hx' | xargs cat",
				'hxq refs Foo src/A.hx | head'
			]) Assert.equals('', bash(root, command, false), command);
			Assert.equals('', respond(root, 'Grep', { pattern: 'foo', path: 'src' }, 'PreToolUse', false));
			Assert.equals('', respond(root, 'Read', { file_path: 'src/A.hx' }, 'PreToolUse'));
			Assert.equals('', respond(root, '', {}, 'Notification'));
			Assert.equals('', respond(root, 'Bash', {}, 'PreToolUse'));
			Assert.equals('', bash(root, 'ls -la && git status'));
			final noInspection: Array<String> = [
				JsonNative.stringify({ cwd: root, tool_name: 'Bash', tool_input: { command: 'ls -la' } }),
				JsonNative.stringify({ cwd: root, tool_name: 'Grep', tool_input: { pattern: 'foo HXQ_OK:prose', path: 'src' } })
			];
			for (payload in noInspection) {
				final result: String = GateHookCommand.respond(
					payload, { enabled: _ -> throw 'unrelated requests must not probe availability', skipParse: _ -> false }, []
				);
				Assert.equals('', result);
			}
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-PROJECT-AVAILABILITY')
	@:killer('M-GATE-HOOK-GIT-PROJECT')
	@:killer('M-GATE-HOOK-PROJECT-DEPTH')
	@:killer('M-GATE-HOOK-SKIP-PARSE-OUTPUT')
	@:killer('M-GATE-HOOK-PROBE-ENV')
	@:killer('M-GATE-HOOK-QUIET-PROBE')
	@:killer('M-GATE-HOOK-PROJECT-BUDGET')
	public function testProjectAndExecutableAreRequired(): Void {
		#if nodejs
		if (Sys.systemName() == 'Windows') {
			Assert.pass();
			return;
		}
		final plain: String = CliFixture.writeTree('gate_without_haxe', [{ name: 'doc.txt', source: '' }]);
		final probe: String -> String = root -> {
			final payload: String = JsonNative.stringify({ cwd: root, hook_event_name: 'SubagentStart' });
			final result: BatchAnswer = BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: payload });
			Assert.equals(0, result.status);
			Assert.equals('', result.err);
			return result.out;
		};
		CliFixture.always(
			CliFixture.removeDir.bind(plain), () -> withProject(root -> {
				final bin: String = Path.join([root, 'probe-bin']);
				final oldPath: Null<String> = Sys.getEnv('PATH');
				FileSystem.createDirectory(bin);
				CliFixture.always(() -> Sys.putEnv('PATH', oldPath), () -> {
					Sys.putEnv('PATH', bin);
					Assert.equals('', probe(root));
					final executable: String = Path.join([bin, 'apq']);
					final ownerExecutable: Int = 0x1C0;
					File.saveContent(executable, '#!/bin/sh\nexit 0\n');
					NodeFs.chmodSync(executable, ownerExecutable);
					Assert.equals('', probe(plain));
					Assert.equals('SubagentStart', JValueTools.stringAt(hook(probe(root)), 'hookEventName'));
					final overlooked: Array<String> = ['.hidden/Hidden.hx', 'node_modules/Module.hx', 'a/b/c/d/Deep.hx'];
					for (relative in overlooked) {
						final file: String = Path.join([plain, relative]);
						FileSystem.createDirectory(Path.directory(file));
						File.saveContent(file, '');
					}
					FileSystem.createDirectory(Path.join([plain, 'Fake.hx']));
					NodeFs.symlinkSync(Path.join([plain, 'doc.txt']), Path.join([plain, 'Link.hx']));
					Assert.equals('', probe(plain));
					final shallow: String = Path.join([plain, 'a/b/c/Shallow.hx']);
					File.saveContent(shallow, '');
					Assert.equals('SubagentStart', JValueTools.stringAt(hook(probe(plain)), 'hookEventName'));
					final missingCwd: String = JsonNative.stringify({ hook_event_name: 'SubagentStart' });
					final fallback: BatchAnswer = BatchRun.answer({ argv: ['gate-hook'], cwd: plain, stdin: missingCwd });
					Assert.equals('', fallback.err);
					Assert.equals('SubagentStart', JValueTools.stringAt(hook(fallback.out), 'hookEventName'));

					Sys.putEnv('PATH', [bin, oldPath ?? ''].join(':'));
					CliFixture.git(plain, ['init', '-q']);
					File.saveContent(Path.join([plain, '.gitignore']), '*.hx\n');
					Assert.equals('', probe(plain));
					CliFixture.git(plain, ['add', '-f', '--', 'a/b/c/Shallow.hx']);
					FileSystem.deleteFile(shallow);
					Assert.equals('SubagentStart', JValueTools.stringAt(hook(probe(plain)), 'hookEventName'));

					Sys.putEnv('PATH', bin);
					final oldRebuild: Null<String> = Sys.getEnv('APQ_AUTO_REBUILD');
					final oldQuiet: Null<String> = Sys.getEnv('APQ_QUIET');
					CliFixture.always(() -> {
						Sys.putEnv('APQ_AUTO_REBUILD', oldRebuild);
						Sys.putEnv('APQ_QUIET', oldQuiet);
					}, () -> {
						Sys.putEnv('APQ_AUTO_REBUILD', '1');
						Sys.putEnv('APQ_QUIET', '0');
						File.saveContent(executable, "#!/bin/sh\n[ \"$APQ_AUTO_REBUILD\" = 0 ] && [ \"$APQ_QUIET\" = 1 ]\n");
						Assert.equals('SubagentStart', JValueTools.stringAt(hook(probe(root)), 'hookEventName'));

						File.saveContent(
							executable,
							'#!/bin/sh\nif [ "$$1" = ast ]; then [ "$$APQ_AUTO_REBUILD" = 1 ] && [ "$$APQ_QUIET" = 0 ] '
							+ "|| exit 1; printf 'parse error\\n' >&2; exit 1; fi\n"
						);
						final request: String = JsonNative.stringify(
							{ tool_name: 'Bash', tool_input: { command: 'cat src/A.hx # HXQ_OK' } }
						);
						Assert.equals('', BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: request }).out);
						final active: String = JsonNative.stringify({ tool_name: 'Bash', tool_input: { command: 'cat src/A.hx' } });
						deny(
							BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: active }).out, 'apq show',
							'availability disables rebuilding'
						);
					});
					File.saveContent(executable, '#!/bin/sh\nexit 0\n');
					final implicitCwd: String = JsonNative.stringify({ tool_name: 'Bash', tool_input: { command: 'cat src/A.hx' } });
					deny(
						BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: implicitCwd }).out, 'apq show',
						'missing cwd uses the launch directory'
					);
					final outside: String = CliFixture.write('gate_external', 'class External {}');
					CliFixture.always(FileSystem.deleteFile.bind(outside), () -> {
						final scratchRequest: String = JsonNative.stringify(
							{ tool_name: 'Bash', tool_input: { command: 'cat "$outside"' } }
						);
						Assert.equals('', BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: scratchRequest }).out);
					});
					Sys.putEnv('PATH', '');
					final absentPath: String = JsonNative.stringify({ cwd: root, hook_event_name: 'SubagentStart' });
					Assert.equals('', BatchRun.answer({ argv: ['gate-hook'], cwd: bin, stdin: absentPath }).out);
					Sys.putEnv('PATH', bin);
					final payload: String = JsonNative.stringify(
						{ cwd: root, tool_name: 'Bash', tool_input: { command: 'cat src/A.hx # HXQ_OK' } }
					);
					function decision(): String return BatchRun.answer({ argv: ['gate-hook'], cwd: root, stdin: payload }).out;
					File.saveContent(executable, "#!/bin/sh\nif [ \"$1\" = ast ]; then printf 'parse error\\n' >&2; exit 1; fi\n");
					Assert.equals('', decision());
					File.saveContent(executable, "#!/bin/sh\nif [ \"$1\" = ast ]; then printf '(module)\\n'; fi\n");
					deny(decision(), 'verified', 'verified escape of a parseable source');
					for (output in ['(ast) parse error', 'banner (module) parse error', 'unrelated failure']) {
						File.saveContent(executable, ["#!/bin/sh\nif [ \"$1\" = ast ]; then printf '%s\\n' '", output, "'; fi\n"].join(''));
						deny(decision(), 'verified', output);
					}

					final budgetRoot: String = CliFixture.writeTree('gate_listing_budget', [{ name: 'child/Last.hx', source: '' }]);
					CliFixture.always(CliFixture.removeDir.bind(budgetRoot), () -> {
						for (index in 0...4998) File.saveContent(Path.join([budgetRoot, '$index.txt']), '');
						Assert.equals('SubagentStart', JValueTools.stringAt(hook(probe(budgetRoot)), 'hookEventName'));
						File.saveContent(Path.join([budgetRoot, 'extra.txt']), '');
						Assert.equals('', probe(budgetRoot));
					});
					File.saveContent(executable, '#!/bin/sh\nexit 1\n');
					Assert.equals('', probe(root));
				});
			})
		);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-CONTEXT')
	@:killer('M-GATE-HOOK-WIRE-EVENT')
	public function testSubagentStartEmitsEngineContext(): Void {
		withProject(root -> {
			final event: Null<JValue> = hook(respond(root, '', {}, 'SubagentStart'));
			Assert.equals('SubagentStart', JValueTools.stringAt(event, 'hookEventName'));
			Assert.isTrue((JValueTools.stringAt(event, 'additionalContext') ?? '').contains('load Skill apq first'));
			Assert.equals(null, JValueTools.stringAt(event, 'permissionDecision'));
			Assert.equals('', respond(root, '', {}, 'SubagentStart', false));
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-NUDGE')
	@:killer('M-GATE-HOOK-NODE-NUDGE')
	public function testTruncationNudgesKeepTheEventAllowed(): Void {
		withProject(root -> {
			final list: Null<JValue> = hook(bash(root, 'hxq refs Foo src/A.hx | head -5'));
			Assert.equals('PreToolUse', JValueTools.stringAt(list, 'hookEventName'));
			Assert.equals(null, JValueTools.stringAt(list, 'permissionDecision'));
			Assert.isTrue((JValueTools.stringAt(list, 'additionalContext') ?? '').contains('--limit N'));
			final bounded: Null<JValue> = hook(bash(root, 'hxq ast src/A.hx | tail -20'));
			Assert.equals(null, JValueTools.stringAt(bounded, 'permissionDecision'));
			Assert.isTrue((JValueTools.stringAt(bounded, 'additionalContext') ?? '').contains('--depth N'));
			Assert.equals('', bash(root, 'hxq refs Foo src | grep Bar'));
			final node: Null<JValue> = hook(bash(root, 'node bin/apq.js ast src/A.hx | tail'));
			Assert.isTrue((JValueTools.stringAt(node, 'additionalContext') ?? '').contains('--depth N'));
			Assert.equals('', bash(root, 'hxq refs Foo src | head'));
			final direct: Null<JValue> = hook(bash(root, 'node apq.js ast src/A.hx | head'));
			Assert.isTrue((JValueTools.stringAt(direct, 'additionalContext') ?? '').contains('--depth N'));
			final apq: Null<JValue> = hook(bash(root, 'apq ast src/A.hx | head'));
			Assert.isTrue((JValueTools.stringAt(apq, 'additionalContext') ?? '').contains('--depth N'));
			Assert.equals('', bash(root, 'echo apq.js ast src/A.hx | head'));
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-FIND-NAMES')
	public function testFindRequiresSourceNamesAndProjectRoots(): Void {
		withProject(root -> {
			for (command in [
				"find src -name '*.txt' -exec cat {} +",
				"find docs -name '*.md' -exec cat /tmp/review.hx \\;",
				"find docs -name '*.md' -exec cat src/A.hx \\; | xargs cat",
				"find src -fprintf report.hx '%p' -exec cat {} +",
				"find src -name '*.hx' -exec echo -exec cat {} +",
				"find src -name '*.hx' -exec cat {}",
				"find src -name '*.hx' -ok cat {} \\;",
				"find src -name '*.hx' | xargs -I cat",
				"find out-logs -name '*.hx' -exec cat {} +",
				"find src -name '*.hx' -exec echo {} +",
				"find src -name '*.hx'",
				"find src -name '*.hx' | xargs",
				"find src -name '*.hx' | xargs -n 1",
				"find cat -name '*.hx'",
				"find out-logs \\( -name '*.hx' \\) -exec cat {} +",
				"find out-logs ! -name '*.hx' -exec cat {} +",
				'echo doc.txt | xargs grep foo',
				'cat src/Missing.hx',
				'cat src/Directory.hx',
				'find out-logs/Dump.hx | xargs cat',
				"find src -name '*.hx' | echo '{}' | grep A",
				'find src > out-logs/files.txt'
			]) Assert.equals('', bash(root, command), command);
			for (command in [
				"find -name '*.hx' -exec cat {} +",
				"find src -name '*.hx' -exec echo {} + -execdir cat {} \\;",
				"find src -name '*.hx' | xargs --max-args 1 --delimiter ' ' -- cat",
				"find src -name '*.hx' | xargs -I <(echo replacement) cat",
				"find -exec cat {} + -name '*.hx'",
				"find out-logs src -name '*.hx' -exec cat {} +",
				"DIR=src; find $DIR -name '*.hx' -exec cat {} +",
				'find src/A.hx | xargs cat',
				"find src \\( -name '*.hx' \\) -exec cat {} +",
				"find src ! -name '*.hx' -exec cat {} +"
			]) deny(bash(root, command), 'apq refs', command);
			deny(bash(root, 'echo src/A.hx | xargs cat'), 'viewing a parseable .hx', 'xargs viewer of a directly named file');
			deny(
				bash(root, "find data -path 'data/*.json' | xargs grep foo"), 'project JSON document', 'xargs search of a find path pattern'
			);
			Assert.equals('', bash('$root/out-logs', 'find -path "$root/src/A.hx" -exec cat {} +'));
			#if nodejs
			if (Sys.systemName() != 'Windows') {
				NodeFs.symlinkSync(Path.join([root, 'src/note.txt']), Path.join([root, 'src/Alias.hx']));
				Assert.equals('', bash(root, 'cat src/Alias.hx'));
			}
			#end
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-EVAL')
	@:killer('M-GATE-HOOK-NESTING-LIMIT')
	@:killer('M-GATE-HOOK-UTILITY-SHELL')
	public function testOnlyShellCommandBodiesAreInspected(): Void {
		withProject(root -> {
			for (command in [
				"eval 'cat' 'src/A.hx'",
				"zsh -lc 'cat src/A.hx'",
				"sh -e -c 'cat src/A.hx'",
				"bash -c \"find src -name '*.hx' -exec cat {} +\"",
				"sh -c 'echo src/A.hx | xargs -n 1 cat'",
				"find src -name '*.hx' -exec sh -c 'cat src/A.hx' sh {} +",
				"echo src/A.hx | xargs -n 1 sh -c 'cat src/A.hx'",
				"find src -name '*.hx' | xargs sh -c 'cat src/A.hx'",
				'MODE=1 cat src/A.hx',
				'env MODE=1 cat src/A.hx',
				"echo $(printf '%s' $(cat src/A.hx))"
			]) deny(bash(root, command), 'apq show', command);
			for (command in [
				"echo -c 'cat src/A.hx'",
				"find src -name '*.hx' -exec echo 'cat src/A.hx' {} +",
				"xargs -n 1 echo 'cat src/A.hx'",
				"find src -name '*.txt' -exec bash -c 'cat src/A.hx' {} +",
				"xargs -n 1 sh -c 'cat src/A.hx'",
				"find out-logs -name '*.hx' | xargs sh -c 'cat src/A.hx'",
				"sh -e 'cat src/A.hx'",
				"sh 'cat src/A.hx'",
				'command read src/A.hx',
				'read src/A.hx',
				"'MODE=1' cat src/A.hx",
				"command 'MODE=1' cat src/A.hx",
				"'if' cat src/A.hx",
				'rtk echo src/A.hx',
				'rtk -n read src/A.hx',
				'env -i',
				'command --',
				'git',
				'git --version',
				'sh -c',
				'env ONLY=assignment'
			]) Assert.equals('', bash(root, command), command);
			for (sample in [
				{ body: 'cat src/A.hx', enclosing: 5 },
				{ body: "find src -name '*.hx' -exec sh -c 'cat src/A.hx' sh {} +", enclosing: 4 }
			]) {
				var nested: String = sample.body;
				for (_ in 0...sample.enclosing) nested = ["echo $(", nested, ')'].join('');
				deny(bash(root, nested), 'apq show', 'nested viewer at the inspection limit for ${sample.body}');
				Assert.equals('', bash(root, ["echo $(", nested, ')'].join('')), 'viewer beyond the inspection limit for ${sample.body}');
			}
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-LOOP')
	@:killer('M-GATE-HOOK-NO-SELECT-FALLBACK')
	public function testLoopFallbackNeedsViewerAndNoStructuralReader(): Void {
		withProject(root -> {
			for (command in [
				"echo src/A.hx | while read f; do cat $f; done",
				"until read f; do cat $f; done < src/A.hx",
				'for choice in src/A.hx; do cat "$$unbound"; done',
				'for ((i=0;i<1;i++)); do cat "$$file"; done < src/A.hx',
				'echo src/A.hx | while read f; do cat "$$f"; done; echo $$(true)'
			]) deny(bash(root, command), 'apq show', command);
			for (command in [
				"echo src/A.hx | while read f; do echo $f; done",
				'echo src/A.hx | while read f; do cat fixture-docs/notes.md; done',
				"echo src/A.hx | while read f; do cat '-$f'; done",
				"echo src/A.hx | while read f; do hxq show $f; cat $f; done",
				"echo src/A.hx | while read f; do git show HEAD:$f; cat $f; done",
				"echo src/A.hx | cat $f",
				"while read f; do cat $f; done < src/note.txt",
				'select choice in src/A.hx; do cat "$$choice"; done'
			]) Assert.equals('', bash(root, command), command);
		});
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-SHELL-LIMIT')
	public function testOversizedBashPayloadFailsOpen(): Void {
		#if nodejs
		final command: String = 'cat src/A.hx; ' + ''.lpad(' ', 1024 * 1024);
		final payload: String = JsonNative.stringify({ tool_name: 'Bash', tool_input: { command: command } });
		final answer: BatchAnswer = BatchRun.answer({ argv: ['gate-hook'], cwd: Sys.getCwd(), stdin: payload });
		Assert.equals(0, answer.status);
		Assert.equals('', answer.out);
		Assert.isTrue(answer.err.contains('shell command exceeds the gate input limit'));
		final limit: String = ''.lpad(' ', 1024 * 1024);
		final allowed: BatchAnswer = BatchRun.answer(
			{ argv: ['gate-hook'], cwd: Sys.getCwd(), stdin: JsonNative.stringify({ tool_name: 'Bash', tool_input: { command: limit } }) }
		);
		Assert.equals(0, allowed.status);
		Assert.equals('', allowed.out);
		Assert.equals('', allowed.err);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-VIEW-REGULAR-FILE')
	public function testViewerIgnoresNamedPipe(): Void {
		#if nodejs
		if (Sys.systemName() == 'Windows') {
			Assert.pass();
			return;
		}
		withProject(root -> {
			final fifo: String = Path.join([root, 'src/Pipe.hx']);
			Assert.equals(0, Sys.command('mkfifo', [fifo]));
			Assert.equals('', bash(root, 'cat src/Pipe.hx'));
			deny(bash(root, 'cat src/A.hx'), 'apq show', 'regular source in the same project');
		});
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-GATE-HOOK-FIELD-DEFAULT')
	public function testHookFieldsDefaultToEmptyStrings(): Void {
		for (input in [
			'{}',
			'{"tool_input":null}',
			'{"tool_input":"cat src/A.hx"}',
			'{"cwd":42,"hook_event_name":true,"tool_name":[],"tool_input":{"command":null,"pattern":{},"path":[],"glob":false,"type":3}}'
		]) {
			final payload: GateHookPayload = GateHookWire.read(input);
			Assert.same(['', '', '', '', '', '', '', ''], [
				payload.cwd,
				payload.event,
				payload.tool,
				payload.command,
				payload.pattern,
				payload.path,
				payload.glob,
				payload.type
			]);
		}
	}

	/** Every text the gate can answer with names `apq`: a refusal naming the retired `hxq` would send the agent to a stub. */
	@:pin('control')
	@:killer('M-GATE-HOOK-RETIRED-NAME')
	@:killer('M-GATE-HOOK-RETIRED-WARNING')
	public function testEveryAnswerNamesApqAlone(): Void {
		final retired: EReg = ~/\bhxq\b/;
		withProject(root -> {
			final answers: Array<String> = [
				for (command in [
					'grep foo src/A.hx',
					'cat src/A.hx',
					"find src -name '*.hx' -exec cat {} +",
					'apq refs Foo src/A.hx | head',
					'apq ast src/A.hx | tail',
					'cat src/A.hx # HXQ_OK:prose',
					'grep foo data/conf.json',
					'cat src/A.hx # HXQ_OK',
					'printf text > src/New.hx',
					'apq new src/New.hx --raw - < fixture-docs/notes.md'
				]) bash(root, command)
			];
			answers.push(respond(root, '', {}, 'SubagentStart'));
			final distinct: Array<String> = [];
			for (answer in answers) {
				Assert.isTrue(answer.contains('apq '), answer);
				Assert.isFalse(retired.match(answer), answer);
				distinct.pushUnique(answer);
			}
			Assert.equals(answers.length, distinct.length, 'each call reaches a text of its own');
		});
	}

	private static function withProject(run: String -> Void): Void {
		final root: String = CliFixture.writeTree('gate_hook', [
			{ name: 'src/A.hx', source: 'class A {}' },
			{ name: 'src/B.hx', source: 'class B {}' },
			{ name: 'src/Skip.hx', source: 'SKIPPARSE' },
			{ name: 'src/A.hx.diff', source: '' },
			{ name: 'src/note.txt', source: '' },
			{ name: 'fixture-docs/notes.md', source: '' },
			{ name: '.claude/workflows/slice.yaml', source: 'task: x' },
			{ name: '.claude/workflows/settings.json', source: '{}' },
			{ name: 'data/conf.json', source: '{}' },
			{ name: 'out-logs/Dump.hx', source: 'class Dump {}' },
			{ name: 'out-logs/rec.json', source: '{}' },
			{ name: 'build.hxml', source: '' }
		]);
		FileSystem.createDirectory(Path.join([root, '.git']));
		FileSystem.createDirectory(Path.join([root, 'src/Directory.hx']));
		CliFixture.always(CliFixture.removeDir.bind(root), () -> run(root));
	}

	private static function bash(root: String, command: String, enabled: Bool = true): String {
		return respond(root, 'Bash', { command: command }, 'PreToolUse', enabled);
	}

	private static function grep(root: String, input: DynamicAccess<String>): String return respond(root, 'Grep', input, 'PreToolUse');

	private static function respond(root: String, tool: String, input: DynamicAccess<String>, event: String, enabled: Bool = true): String {
		final payload: String = JsonNative.stringify({
			hook_event_name: event,
			tool_name: tool,
			cwd: root,
			tool_input: input
		});
		return GateHookCommand.respond(
			payload,
			{ enabled: _ -> enabled, skipParse: file -> Path.withoutDirectory(file) == 'Skip.hx' },
			['/tmp', '/private/tmp', Sys.getEnv('TMPDIR') ?? '']
		);
	}

	private static function hook(output: String): Null<JValue> {
		return output == '' ? null : JValueTools.field(JValueParser.parse(output), 'hookSpecificOutput');
	}

	private static function deny(output: String, query: String, label: String): Void {
		final decision: Null<JValue> = hook(output);
		Assert.equals('PreToolUse', JValueTools.stringAt(decision, 'hookEventName'), label);
		Assert.equals('deny', JValueTools.stringAt(decision, 'permissionDecision'), label);
		Assert.isTrue((JValueTools.stringAt(decision, 'permissionDecisionReason') ?? '').contains(query), label);
	}

}
