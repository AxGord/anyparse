package unit.cli;

#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end
import anyparse.query.Cli;

/**
 * What a write op's `--fix` may do to the code the op itself wrote: leave it, and rank it.
 *
 * A private helper added ahead of the edit that calls it has no caller yet, so a dead-code
 * verdict on it describes a program the op has not finished writing. A member with a doc comment
 * starts its finding on the comment line, which is not a code line the write changed.
 */
class WriteFixKeepsWrittenCodeCliTest extends Test {

	/** A new private member nothing calls yet survives the op's own `--fix`. */
	@:pin('control')
	@:killer('M-POST-WRITE-FIX-DELETES-UNREFERENCED')
	public function testANewUnreferencedPrivateMemberSurvivesTheOpsFix(): Void {
		#if (sys || nodejs)
		final file: String = fixture();
		Assert.equals(0, Cli.run([
			'add-member',
			file,
			'--type',
			'C',
			'--write',
			'--fix',
			'private static function helperX(a: Int, b: Int): Int { final c = a + b; return c * 2; }'
		]), 'the write lands');
		Assert.isTrue(File.getContent(file).indexOf('helperX') >= 0, 'the member the op added is still there');
		FileSystem.deleteFile(file);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A doc-commented public member added after a private one is ranked ahead of it by the op's own `--fix`. */
	@:pin('control')
	@:killer('M-POST-WRITE-FIX-DOC-COMMENT-DETACHED')
	public function testADocCommentedMemberIsRankedByTheOpsFix(): Void {
		#if (sys || nodejs)
		final file: String = fixture();
		Assert.equals(0, Cli.run([
			'add-member',
			file,
			'--type',
			'C',
			'--write',
			'private static function aaa(): Int { return 2; }'
		]));
		Assert.equals(0, Cli.run([
			'add-member',
			file,
			'--type',
			'C',
			'--write',
			'--fix',
			'/** doc line */\npublic static function docced(): Int { return 3; }'
		]), 'the write lands');
		final after: String = File.getContent(file);
		Assert.isTrue(after.indexOf('function docced') >= 0 && after.indexOf('function aaa') >= 0, 'both members are present');
		Assert.isTrue(after.indexOf('function docced') < after.indexOf('function aaa'), 'the public member precedes the private one');
		FileSystem.deleteFile(file);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** `lint --keep-unreferenced` is what the op passes: without it the same `--fix` deletes a private member nothing calls. */
	public function testKeepUnreferencedSetsTheLintFixApart(): Void {
		#if (sys || nodejs)
		final source: String = 'package pkg;\n\nclass C {\n\n\tpublic static function run(): Int {\n\t\treturn 1;\n\t}\n\n'
			+ '\tprivate static function helperX(a: Int): Int {\n\t\treturn a * 2;\n\t}\n\n}\n';
		final kept: String = CliFixture.write('writefixkeeps', source);
		final deleted: String = CliFixture.write('writefixkeeps', source);
		Assert.equals(0, Cli.run(['fmt', kept, deleted, '--write']), 'the fixtures canonicalise');
		Assert.equals(0, Cli.run(['lint', kept, '--no-oracle', '--fix', '--keep-unreferenced']), 'the kept run succeeds');
		Assert.equals(0, Cli.run(['lint', deleted, '--no-oracle', '--fix']), 'the plain run succeeds');
		Assert.isTrue(File.getContent(kept).indexOf('helperX') >= 0, 'the flag keeps the unreferenced private member');
		Assert.isFalse(File.getContent(deleted).indexOf('helperX') >= 0, 'a plain --fix deletes it');
		FileSystem.deleteFile(kept);
		FileSystem.deleteFile(deleted);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The flag also holds back the other two reference verdicts: an unused import and an unused parameter survive it and go without it. */
	public function testKeepUnreferencedKeepsAnUnusedImportAndParameter(): Void {
		#if (sys || nodejs)
		final source: String = 'package pkg;\n\nimport haxe.ds.StringMap;\n\nclass C {\n\n\tpublic static function run(): Int {\n'
			+ '\t\treturn twice(1, 2);\n\t}\n\n\tprivate static function twice(a: Int, b: Int): Int {\n\t\treturn a * 2;\n'
			+ '\t}\n\n}\n';
		final kept: String = CliFixture.write('writefixkeeps', source);
		final removed: String = CliFixture.write('writefixkeeps', source);
		Assert.equals(0, Cli.run(['fmt', kept, removed, '--write']), 'the fixtures canonicalise');
		Assert.equals(0, Cli.run(['lint', kept, '--no-oracle', '--fix', '--keep-unreferenced']), 'the kept run succeeds');
		Assert.equals(0, Cli.run(['lint', removed, '--no-oracle', '--fix']), 'the plain run succeeds');
		final after: String = File.getContent(kept);
		Assert.isTrue(after.indexOf('StringMap') >= 0, 'the flag keeps the unused import');
		Assert.isTrue(after.indexOf('b:Int') >= 0 || after.indexOf('b: Int') >= 0, 'and the unused parameter');
		final plain: String = File.getContent(removed);
		Assert.isFalse(plain.indexOf('StringMap') >= 0, 'a plain --fix removes the import');
		Assert.isFalse(plain.indexOf('b:Int') >= 0 || plain.indexOf('b: Int') >= 0, 'and the parameter');
		FileSystem.deleteFile(kept);
		FileSystem.deleteFile(removed);
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/** A canonical one-method class, so the op's write does not first refuse a file it would have to reformat. */
	private static function fixture(): String {
		final path: String = CliFixture.write(
			'writefixkeeps', 'package pkg;\n\nclass C {\n\n\tpublic static function run(): Int {\n\t\treturn 1;\n\t}\n\n}\n'
		);
		Assert.equals(0, Cli.run(['fmt', path, '--write']), 'the fixture canonicalises');
		return path;
	}
	#end

}
