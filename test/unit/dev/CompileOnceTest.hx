package unit.dev;

import devkit.Cmd.cmd;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;
import unit.cli.CliFixture;

using StringTools;

/** `CompileOnce`, over a stand-in compiler that notes each call: what is answered from a kept compile and what is not. */
@:nullSafety(Strict) final class CompileOnceTest extends Test {

	/** A repeat from another directory leaves the same output, streams and macro log unrun; a changed byte or flag compiles. */
	@:pin('control')
	@:killer('M-COMPILE-ONCE-IGNORES-CONTENT', 'M-COMPILE-ONCE-KEEPS-NOTHING', 'M-COMPILE-ONCE-DROPS-MACRO-LOG')
	public function testARepeatedInputIsCompiledOnceAndAnyOtherIsCompiled(): Void {
		compiling((dir, compile, calls) -> {
			final log: String = dir.file('log');
			for (tree in ['one', 'two']) {
				final made: Result = compile(tree, []);
				Assert.isTrue(made.ok, made.err + made.failure);
				Assert.equals('built', made.out.trim());
				Assert.equals('warned', made.err.trim());
				Assert.equals('class A {}', File.getContent(dir.file('$tree.js')));
				Assert.isTrue(FileSystem.exists(log), 'the macro log of $tree');
				Assert.equals('7', File.getContent(log).trim());
				FileSystem.deleteFile(log);
			}
			Assert.equals(1, calls());
			File.saveContent(dir.file('two/A.hx'), 'class B {}');
			Assert.isTrue(compile('two', []).ok);
			Assert.equals('class B {}', File.getContent(dir.file('two.js')));
			Assert.equals(2, calls());
			Assert.isTrue(compile('two', ['-D', 'other']).ok);
			Assert.equals(3, calls());
		});
	}

	/** A refused compile reaches the compiler each time, and so does a call that names no output. */
	@:pin('control')
	@:killer('M-COMPILE-ONCE-HIDES-FAILURE')
	public function testAFailedCompileAndACallWithNoOutputAreNotKept(): Void {
		compiling((dir, compile, calls) -> {
			File.saveContent(dir.file('one/broken'), '');
			for (_ in 0...2) {
				final refused: Result = compile('one', []);
				Assert.equals(3, refused.status);
				Assert.equals('refused', refused.err.trim());
			}
			Assert.equals(2, calls());
			for (_ in 0...2) Assert.equals('built', cmd('haxe -version').at(dir.file('two')).check().out.trim());
			Assert.equals(4, calls());
		});
	}

	/** `body` over two directories holding the same source, a compile of one of them, and the count of the calls the compiler met. */
	private static function compiling(body: (dir: TempDir, compile: (String, Array<String>) -> Result, calls: () -> Int) -> Void): Void {
		TempDir.with(dir -> {
			final calls: String = dir.file('calls');
			for (tree in ['one', 'two']) {
				FileSystem.createDirectory(dir.file(tree));
				File.saveContent(dir.file('$tree/A.hx'), 'class A {}');
			}
			FileSystem.createDirectory(dir.file('bin'));
			File.saveContent(dir.file('bin/haxe'), [
				'#!/bin/sh',
				'echo call >> "$calls"',
				'if [ -f broken ]; then echo refused >&2; exit 3; fi',
				'if [ "$$1" = -js ]; then cat A.hx > "$$2"; echo 7 >> "$$APQ_MUTANT_MACRO_LOG"; echo warned >&2; fi',
				'echo built',
				''
			].join('\n'));
			js.node.Fs.chmodSync(dir.file('bin/haxe'), '755');
			CliFixture.withEnvironment([
				'PATH' => '${dir.file('bin')}:${Sys.getEnv('PATH') ?? ''}',
				'APQ_MUTANT_MACRO_LOG' => dir.file('log')
			], () ->
				CompileOnce.during(() ->
					body(
						dir, (tree, flags) -> cmd('haxe -js ${dir.file('$tree.js')} $flags').at(dir.file(tree)).run(),
						() -> File.getContent(calls).split('\n').length - 1
					)
				));
		});
	}

}
