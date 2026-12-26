package unit.cli;

import anyparse.query.Cli;
import anyparse.runtime.LineEnding;

using StringTools;

/** The write ops on a CRLF file: whatever text an op splices in, the file it writes still ends every line in CRLF. */
@:nullSafety(Strict) class CrlfWriteOpsCliTest extends Test {

	private static final SOURCE: String =
		'package;\n\nclass A {\n\tfunction f():Int {\n\t\treturn g(1 + 2);\n\t}\n\n\tfunction g(x:Int):Int {\n\t\treturn x;\n\t}\n}\n';

	/** `patch` with LF fragments, the old one matched across the CRLF lines of the file. */
	public function testPatch(): Void {
		assertCrlf(
			after(
				[
					{ name: 'A.hx', source: crlf(SOURCE) },
					{
						name: 'payload.txt',
						source: 'function f():Int {\n\treturn g(1 + 2);\n====\nfunction f():Int {\n\tfinal a:Int = 3;\n\treturn g(a);\n'
					}
				],
				dir -> [
					'patch',
					'$dir/A.hx',
					'--select',
					'FnMember:f',
					'--from-file',
					'$dir/payload.txt',
					'--write'
				]
			),
			'final a:Int = 3;'
		);
	}

	/** `add-member` with an LF member longer than the file it lands in. */
	@:pin('control')
	@:killer('M-SPLICE-ENDING-NOT-CARRIED')
	public function testAddMember(): Void {
		assertCrlf(
			after(
				[
					{ name: 'A.hx', source: 'class A {}\r\n' },
					{ name: 'payload.txt', source: '/**\n * Doc.\n */\nfunction h():Void {\n\th();\n}\n' }
				],
				dir -> [
					'add-member',
					'$dir/A.hx',
					'--type',
					'A',
					'--from-file',
					'$dir/payload.txt',
					'--write'
				]
			),
			'function h():Void'
		);
	}

	/** `lint --fix` edits a CRLF file and leaves it CRLF. */
	public function testLintFix(): Void {
		final out: String = after(
			[{ name: 'A.hx', source: 'import haxe.Json;\r\n\r\nclass A {}\r\n' }],
			dir -> ['lint', '$dir/A.hx', '--rule', 'unused-import', '--fix', '--no-oracle']
		);
		Assert.equals('class A {}\r\n', out);
	}

	/** `extract-var` writes its splice without the writer, whatever the file's layout. */
	@:pin('control')
	@:killer('M-EXTRACT-VAR-ENDING-NOT-CARRIED')
	public function testExtractVar(): Void {
		assertCrlf(
			after(
				[{ name: 'A.hx', source: crlf(SOURCE).replace('x:Int', 'x : Int') }],
				dir -> ['extract-var', '$dir/A.hx', '--match', '1 + 2', 'sum', '--write']
			),
			'g(sum)'
		);
	}

	/**
	 * `move` lands an LF type in a CRLF file as CRLF: re-emitted, where the moved text is most of the file, and spliced
	 * into a file the writer would lay out otherwise.
	 */
	@:pin('control')
	@:killer('M-MOVE-ENDING-NOT-CARRIED')
	public function testMoveIntoCrlfFile(): Void {
		for (target in ['class B {}', 'class B{}']) assertCrlf(
			after(
				[
					{ name: 'B.hx', source: 'class C {}\n\nclass Moved {\n\t/**\n\t * Doc.\n\t */\n\tpublic final x:Int = 1;\n}\n' },
					{ name: 'A.hx', source: 'package;\r\n\r\n$target\r\n' }
				],
				dir -> [
					'move',
					'$dir/B.hx',
					'--select',
					'ClassDecl:Moved',
					'$dir/A.hx',
					'--scope',
					dir,
					'--write'
				]
			),
			'class Moved'
		);
	}

	/** A module move that has to import a sibling left behind writes the import in the ending of the module it moved. */
	@:pin('control')
	@:killer('M-MODULE-MOVE-ENDING-NOT-CARRIED')
	public function testModuleMoveAddsItsImportInCrlf(): Void {
		assertCrlf(
			after(
				[
					{ name: 'a/A.hx', source: 'package a;\r\n\r\nclass A {\r\n\tfinal b : B;\r\n}\r\n' },
					{ name: 'a/B.hx', source: 'package a;\n\nclass B {}\n' }
				],
				dir -> [
					'move',
					'$dir/a/A.hx',
					'--to',
					'$dir/c',
					'--scope',
					dir,
					'--write',
					'--no-verify'
				],
				'c/A.hx'
			),
			'import a.B;'
		);
	}

	/**
	 * A fix whose text holds a lone `\r` inside a string and no line
	 * break leaves the string its value, in an LF file and in a CRLF one.
	 */
	@:pin('control')
	@:killer('M-LINE-ENDING-LONE-CR-GUESSED')
	public function testLintFixKeepsALoneCarriageReturnOfAString(): Void {
		final source: String =
			'class A {\n\tstatic function f(c:Bool):String {\n\t\tif (c) {\n\t\t\treturn "a\rb";\n\t\t}\n\t\treturn "q";\n\t}\n}\n';
		for (text in [source, crlf(source)]) {
			final out: String = after(
				[{ name: 'A.hx', source: text }], dir -> ['lint', '$dir/A.hx', '--rule', 'prefer-ternary-return', '--fix', '--no-oracle']
			);
			Assert.stringContains('return c ? "a\rb" : "q";', out);
		}
	}

	private static function crlf(text: String): String {
		return LineEnding.convert(text, LineEnding.CRLF);
	}

	private static function assertCrlf(out: String, holds: String): Void {
		Assert.stringContains(holds, out);
		Assert.equals(crlf(out), out, 'every line ends in CRLF');
	}

	/** The text of `read` once the op `args` spells has run over `files`. */
	private static function after(
		files: Array<{ name: String, source: String }>, args: (dir: String) -> Array<String>, read: String = 'A.hx'
	): String {
		final dir: String = CliFixture.writeTree('apq_crlf_ops', files.concat([{ name: 'hxformat.json', source: '{}' }]));
		var out: String = '';
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> {
			Assert.equals(0, Cli.run(args(dir)));
			out = sys.io.File.getContent('$dir/$read');
		});
		return out;
	}

}
