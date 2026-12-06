package unit.dev;

import dev.ScrubGuard;
import devkit.Cmd.cmd;
import sys.FileSystem;
import sys.io.File;

/**
 * `dev scrub-guard --range` refuses non-English text: an added line holding a Cyrillic letter, named by its file and
 * line, and a commit message line, unless the file is one the guard's explicit list allows. The Cyrillic letter is
 * built from its code so this file stays English itself.
 */
@:nullSafety(Strict) final class ScrubCyrillicTest extends Test {

	/** A file the guard's list allows to hold Cyrillic: a fixture of code that reads non-English text. */
	private static final ALLOWED: String = 'test/unit/query/CodepointIndexTest.hx';

	@:pin('control')
	@:killer('M-SCRUB-NON-ENGLISH-BLIND')
	public function testAddedCyrillicIsRefusedWithItsLocation(): Void {
		TempDir.with(dir -> {
			final root: String = repo(dir.file('repo'));
			File.saveContent('$root/example.txt', 'first\n');
			commit(root, 'base');
			File.saveContent('$root/example.txt', 'first\nplain\n${letter()}\n');
			commit(root, 'added');
			Assert.same(['example.txt:3: non-English text'], ScrubGuard.scanRange('HEAD~1..HEAD', [], root));
		});
	}

	/** A line the base already holds is not the range's: only what the range adds is read. */
	@:pin('control')
	@:killer('M-SCRUB-NON-ENGLISH-BLIND')
	public function testCyrillicTheBaseHoldsIsNotTheRangesOwn(): Void {
		TempDir.with(dir -> {
			final root: String = repo(dir.file('repo'));
			File.saveContent('$root/example.txt', '${letter()}\n');
			commit(root, 'base');
			File.saveContent('$root/example.txt', '${letter()}\nplain\n');
			commit(root, 'plain');
			Assert.same([], ScrubGuard.scanRange('HEAD~1..HEAD', [], root));
			File.saveContent('$root/example.txt', '${letter()}\nplain\nmore ${letter()}\n');
			commit(root, 'more');
			Assert.same(['example.txt:3: non-English text'], ScrubGuard.scanRange('HEAD~1..HEAD', [], root));
		});
	}

	@:pin('control')
	@:killer('M-SCRUB-NON-ENGLISH-PATHS-IGNORED')
	public function testAFileTheListNamesMayAddCyrillic(): Void {
		TempDir.with(dir -> {
			final root: String = repo(dir.file('repo'));
			File.saveContent('$root/example.txt', 'first\n');
			commit(root, 'base');
			FileSystem.createDirectory('$root/test/unit/query');
			File.saveContent('$root/$ALLOWED', 'final s = "${letter()}";\n');
			File.saveContent('$root/other.txt', '${letter()}\n');
			commit(root, 'fixture');
			Assert.same(['other.txt:1: non-English text'], ScrubGuard.scanRange('HEAD~1..HEAD', [], root));
		});
	}

	@:pin('control')
	@:killer('M-SCRUB-NON-ENGLISH-MESSAGE-BLIND')
	public function testACommitMessageInCyrillicIsRefused(): Void {
		TempDir.with(dir -> {
			final root: String = repo(dir.file('repo'));
			File.saveContent('$root/example.txt', 'first\n');
			commit(root, 'base');
			File.saveContent('$root/example.txt', 'first\nplain\n');
			commit(root, 'subject\n\nbody ${letter()}');
			Assert.same(['messages HEAD~1..HEAD:4: non-English text'], ScrubGuard.scanRange('HEAD~1..HEAD', [], root));
		});
	}

	/**
	 * Only the Cyrillic block is non-English text: its first and last code points are refused, the code points beside it
	 * and other non-ASCII text (an em dash) are not.
	 */
	@:pin('control')
	@:killer('M-SCRUB-NON-ENGLISH-BLIND')
	public function testOnlyTheCyrillicBlockIsRefused(): Void {
		final codes: Array<Int> = [0x3FF, 0x400, 0x4FF, 0x500, 0x2014];
		Assert.same(
			['a.txt:2: non-English text', 'a.txt:3: non-English text'],
			ScrubGuard.nonEnglish(
				[ for (n => code in codes) { path: 'a.txt', line: n + 1, text: 'x${String.fromCharCode(code)}' } ], 'messages', ''
			)
		);
	}

	/** A fresh repository at `root`. */
	private static function repo(root: String): String {
		FileSystem.createDirectory(root);
		cmd('git init -q $root').check();
		return root;
	}

	/** Commit every change of the repository at `root` with `message`. */
	private static function commit(root: String, message: String): Void {
		cmd('git -C $root add -A').check();
		cmd('git -c user.name=gate -c user.email=gate@example.com -c commit.gpgsign=false -C $root commit -qm $message').check();
	}

	/** A Cyrillic capital A. */
	private static function letter(): String {
		return String.fromCharCode(0x410);
	}

}
