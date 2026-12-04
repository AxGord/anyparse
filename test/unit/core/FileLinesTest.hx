package unit.core;

import anyparse.core.ContentHash;
import anyparse.core.FileLines;
import anyparse.core.TempScratch;

using StringTools;

/**
 * `FileLines` hands out a file's lines as `split('\n')` cuts its text, a line longer than the chunk it reads at a time and
 * a character cut by a chunk's edge included, and hashes the file as `ContentHash` hashes its text.
 */
@:nullSafety(Strict)
class FileLinesTest extends Test {

	/** The size of the chunk `FileLines` reads at a time, which the fixture's long lines and cut character straddle. */
	private static inline final CHUNK: Int = 1 << 20;

	@:pin('control')
	@:killer('M-FILE-LINES-CARRY-DROPPED')
	public function testAFileReadsAsItsTextSplitsAcrossChunkEdges(): Void {
		#if (sys || nodejs)
		final text: String = fixture();
		final path: String = written(text);
		final lines: FileLines = FileLines.open(path);
		final expected: Array<String> = text.split('\n');
		final first: Array<String> = [ for (line in lines) line ];
		lines.rewind();
		final again: Array<String> = [ for (line in lines) line ];
		lines.close();
		sys.FileSystem.deleteFile(path);
		Assert.equals(expected.length, first.length);
		Assert.isTrue(first.join('\n') == text, 'the lines read join back to the text');
		Assert.isTrue(again.join('\n') == text, 'the lines read again from the first join back to the text');
		#else
		Assert.pass();
		#end
	}

	public function testAFinalNewlineEndsTheLastLineWithNoEmptyLineAfter(): Void {
		#if (sys || nodejs)
		for (text => expected in [
			'a\nb\n' => ['a', 'b'],
			'a\n\n' => ['a', ''],
			'' => [],
			'\n' => [''],
			'a' => ['a']
		]) {
			final path: String = written(text);
			final lines: FileLines = FileLines.open(path);
			Assert.same(expected, [ for (line in lines) line ], 'the lines of ${text.replace('\n', '\\n')}');
			lines.close();
			sys.FileSystem.deleteFile(path);
		}
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-CONTENT-HASH-INPUT-CHUNK')
	public function testAFileHashesAsItsTextAndReadsFromItsFirstLineAfter(): Void {
		#if (sys || nodejs)
		final text: String = fixture();
		final path: String = written(text);
		final lines: FileLines = FileLines.open(path);
		final first: String = lines.next();
		final digest: String = lines.md5();
		final head: String = lines.next();
		lines.close();
		sys.FileSystem.deleteFile(path);
		Assert.isTrue(first.length > 0, 'a line was read before the hash');
		Assert.equals(ContentHash.md5(text), digest);
		Assert.isTrue(head == text.substring(0, text.indexOf('\n')), 'the line after the hash is the first');
		#else
		Assert.pass();
		#end
	}

	/**
	 * A text whose first line ends in a three-byte character cut by the first chunk's edge, then a line longer than two chunks
	 * holding characters outside ASCII, short lines, an empty one, and a last line with no newline after it.
	 */
	private static function fixture(): String {
		final long: StringBuf = new StringBuf();
		for (_ in 0...(CHUNK * 5 >> 4)) long.add('ccccccé');
		return [
			''.lpad('a', CHUNK - 1) + '—bbbb',
			long.toString(),
			'short',
			'',
			'{"k":"end"}',
			'last'
		].join('\n');
	}

	/** A file holding `text`, under this process's scratch name. */
	private static function written(text: String): String {
		final path: String = TempScratch.slot('file-lines', '.txt');
		sys.io.File.saveContent(path, text);
		return path;
	}

}
