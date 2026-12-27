package unit.cli;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.query.Cli;

/**
 * `apq set-doc` on a declaration with several doc blocks in a row above it: the nearest one is
 * the declaration's and is replaced, any other documents something else, so it stays and the
 * report says it is there. Driven through `Cli.run`, since the report line is half the contract.
 */
class SetDocNeighbourDocTest extends Test {

	/** The block above the declaration's own doc survives the write, in its place. */
	@:pin('control')
	@:killer('M-SET-DOC-EVERY-BLOCK')
	public function testFurtherDocIsKept(): Void {
		assertWrites(
			'/** One, orphaned. */\n\t/** Two. */', '/** One, orphaned. */\n\t/**\n\t * Three.\n\t */',
			' (a further doc block stands above it, kept: "One, orphaned.")'
		);
	}

	/** The one line printed says a further block stands there and opens with its words, gutter off. */
	@:pin('control')
	@:killer('M-SET-DOC-FURTHER-SILENT')
	public function testFurtherDocIsReported(): Void {
		final above: String = '/**\n\t * One,\n\t * orphaned.\n\t */';
		assertWrites(
			'$above\n\t/** Two. */', '$above\n\t/**\n\t * Three.\n\t */', ' (a further doc block stands above it, kept: "One, orphaned.")'
		);
	}

	/** Of two further blocks both stay, and the note quotes the nearer one alone, cut short when it is long. */
	@:pin('control')
	@:killer('M-SET-DOC-EVERY-BLOCK')
	@:killer('M-SET-DOC-NOTE-UNCUT')
	public function testNearestOfSeveralFurtherDocsIsQuotedCut(): Void {
		final above: String =
			'/** Zero. */\n\t/** A further doc block whose own words run well past what the one line of the report will quote. */';
		assertWrites(
			'$above\n\t/** Two. */', '$above\n\t/**\n\t * Three.\n\t */',
			' (a further doc block stands above it, kept: "A further doc block whose own words run well past what the o")'
		);
	}

	/** The preview says it too, and writes nothing: there the note comes while the edit can still be dropped. */
	@:pin('control')
	@:killer('M-SET-DOC-FURTHER-SILENT')
	public function testPreviewReportsTheFurtherDoc(): Void {
		#if (sys || nodejs)
		final before: String = member('/** One, orphaned. */\n\t/** Two. */');
		final path: String = CliFixture.write('set_doc_neighbour_preview', before);
		var err: String = '';
		final shown: String = CliFixture.captureStdout(
			() -> err = CliFixture.captureStderr(() -> Assert.equals(0, Cli.run(['set-doc', path, '--select', 'FnMember:f', 'Three.'])))
		);
		Assert.equals(before, File.getContent(path));
		#if nodejs
		Assert.equals(member('/** One, orphaned. */\n\t/**\n\t * Three.\n\t */'), shown);
		Assert.equals(
			'apq set-doc: $path NOT written — this is a preview on stdout (a further doc block stands above it, kept: "One, orphaned.")'
			+ '; re-run with --write to apply\n',
			err
		);
		#end
		FileSystem.deleteFile(path);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A declaration with only its own doc gets the plain report: there is nothing to say. */
	@:pin('control')
	@:killer('M-SET-DOC-OWN-REPORTED')
	public function testOwnDocAloneIsNotReported(): Void {
		assertWrites('/** Two. */', '/**\n\t * Three.\n\t */');
	}

	/** A plain block comment above the doc (a section banner) is kept too, and is no doc to report. */
	@:pin('control')
	@:killer('M-SET-DOC-BANNER-REPORTED')
	public function testPlainBlockAboveIsNotReported(): Void {
		assertWrites('/* section */\n\t/** Two. */', '/* section */\n\t/**\n\t * Three.\n\t */');
	}

	/**
	 * `set-doc … 'Three.' --write` over a member headed by `comments` leaves it headed by `expected`;
	 * the one line printed is `wrote <file>` and then `tail`.
	 */
	private function assertWrites(comments: String, expected: String, tail: String = ''): Void {
		#if (sys || nodejs)
		final path: String = CliFixture.write('set_doc_neighbour', member(comments));
		final err: String = CliFixture.captureStderr(() ->
			Assert.equals(0, Cli.run(['set-doc', path, '--select', 'FnMember:f', 'Three.', '--write']))
		);
		Assert.equals(member(expected), File.getContent(path));
		#if nodejs
		Assert.equals('apq set-doc: wrote $path$tail\n', err);
		#end
		FileSystem.deleteFile(path);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A class whose one member stands under `comments`. */
	private function member(comments: String): String {
		return 'class C {\n\n\t$comments\n\tfunction f():Int\n\t\treturn 1;\n\n}\n';
	}

}
