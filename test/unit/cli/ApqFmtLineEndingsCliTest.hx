package unit.cli;

import anyparse.query.Cli;

using StringTools;

/**
 * `apq fmt` never reads a line ending as drift: a file is compared and written in its own ending, and in the one
 * `lineEnds.lineEndCharacter` names when the config states it.
 */
@:nullSafety(Strict) class ApqFmtLineEndingsCliTest extends Test {

	/** Canonical by the default config, with breaks inside a doc comment, a block comment and a string. */
	private static final CANONICAL: String =
		'class A {\n\t/**\n\t * Doc.\n\t */\n\tfinal s:String = "a\n\tb"; // tail\n\n\t/* block\n\t\tmore */\n\tfinal t:Int = 1;\n}\n';

	/** The same type with real drift on one line. */
	private static final DRIFTING: String = CANONICAL.replace('t:Int = 1', 't:Int=1');

	/** `CANONICAL` in CRLF is listed by nothing, and `--write` and `--verify` leave its bytes alone. */
	@:pin('control')
	@:killer('M-LINE-ENDING-NOT-RESTORED')
	public function testCanonicalCrlfFileIsNoDrift(): Void {
		final source: String = crlf(CANONICAL);
		Assert.equals('', listed(source));
		Assert.equals(source, written(source));
	}

	/** A drifting CRLF file is listed, and written with CRLF on every line. */
	@:pin('control')
	@:killer('M-LINE-ENDING-NOT-RESTORED')
	public function testDriftingCrlfFileKeepsCrlf(): Void {
		final source: String = crlf(DRIFTING);
		Assert.notEquals('', listed(source));
		Assert.equals(crlf(CANONICAL), written(source));
	}

	/** An LF file stays LF. */
	public function testLfFileStaysLf(): Void {
		Assert.equals('', listed(CANONICAL));
		Assert.equals(CANONICAL, written(DRIFTING));
	}

	/** A file that mixes endings takes the one most of its lines use. */
	@:pin('control')
	@:killer('M-LINE-ENDING-ANY-CRLF')
	public function testMixedFileTakesTheEndingOfMostLines(): Void {
		Assert.equals(crlf(CANONICAL), written(crlf(CANONICAL).replace('class A {\r\n', 'class A {\n')));
		Assert.equals(CANONICAL, written(CANONICAL.replace('class A {\n', 'class A {\r\n')));
	}

	/** A canonical CRLF diagram is no drift to the Mermaid writer either. */
	@:pin('control')
	@:killer('M-MERMAID-ENDING-NOT-KEPT')
	public function testCanonicalCrlfDiagramIsNoDrift(): Void {
		final path: String = CliFixture.writeAs('apq_fmt_line_endings', 'mmd', 'graph TD\r\nA --> B\r\nB --> C\r\n');
		CliFixture.always(() -> sys.FileSystem.deleteFile(path), () -> {
			var exit: Int = -1;
			Assert.equals('', CliFixture.captureStdout(() -> exit = Cli.run(['fmt', path, '--list', '--lang', 'mermaid'])));
			Assert.equals(0, exit, 'the diagram is read');
		});
	}

	/** A config that names an ending wins over the file's own, comments and strings included; `auto` names none. */
	@:pin('control')
	@:killer('M-FMT-STATED-ENDING-IGNORED')
	public function testStatedEndingWins(): Void {
		Assert.equals(crlf(CANONICAL), written(CANONICAL, 'CRLF'));
		Assert.equals(crlf(CANONICAL), written(crlf(CANONICAL), 'CRLF'));
		Assert.equals(CANONICAL, written(crlf(CANONICAL), 'LF'));
		Assert.equals(crlf(CANONICAL), written(crlf(CANONICAL), 'auto'));
	}

	/** A `@formatter:off` region of a CRLF file keeps its own layout while the drift outside it is fixed, all of it in CRLF. */
	@:pin('control')
	@:killer('M-LINE-ENDING-WRITER-SEES-CR')
	public function testFormatterOffRegionKeepsItsLayoutInCrlf(): Void {
		final region: String = '\t// @formatter:off\n\tfinal m:Array<Int> = [1,0,\n\t                      0,1];\n\t// @formatter:on\n';
		final canonical: String = 'class A {\n$region\n\tfinal t:Int = 1;\n}\n';
		Assert.equals(canonical, written(canonical), 'the region is canonical as it stands');
		Assert.equals(crlf(canonical), written(crlf(canonical.replace('t:Int = 1', 't:Int=1'))));
	}

	private static function crlf(text: String): String {
		return text.replace('\n', '\r\n');
	}

	/** What `fmt --list` prints on stdout for a file of `source`. */
	private static function listed(source: String): String {
		var out: String = '';
		inFixture(source, null, dir -> out = CliFixture.captureStdout(() -> Cli.run(['fmt', '$dir/A.hx', '--list'])));
		return out;
	}

	/** The bytes `fmt --write` leaves, once `--verify` and a second `--list` have found nothing to say about them. */
	private static function written(source: String, ?ending: String): String {
		var out: String = '';
		inFixture(source, ending, dir -> {
			Assert.equals(0, Cli.run(['fmt', '$dir/A.hx', '--verify']), 'only whitespace may change');
			Assert.equals(0, Cli.run(['fmt', '$dir/A.hx', '--write']));
			out = sys.io.File.getContent('$dir/A.hx');
			Assert.equals('', CliFixture.captureStdout(() -> Cli.run(['fmt', '$dir/A.hx', '--list'])), 'the written file is canonical');
		});
		return out;
	}

	private static function inFixture(source: String, ending: Null<String>, body: (dir: String) -> Void): Void {
		final config: String = ending == null ? '{}' : '{"lineEnds": {"lineEndCharacter": "$ending"}}';
		final dir: String = CliFixture.writeDir(
			'apq_fmt_line_endings', [{ name: 'A.hx', source: source }, { name: 'hxformat.json', source: config }]
		);
		CliFixture.always(CliFixture.removeDir.bind(dir), () -> body(dir));
	}

}
