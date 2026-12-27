package unit.check.haxe.oracle;

import anyparse.check.haxe.oracle.OracleDataFiles;
import sys.io.File;

/** Which files beside a build's sources `OracleDataFiles` compares two checkouts by. */
@:nullSafety(Strict) final class OracleDataFilesTest extends Test {

	/** Two directories holding one content digest alike, and a file the sources' fingerprint holds is left to it. */
	public function testTwoDirectoriesOfOneContentDigestAlike(): Void {
		final first: String = project();
		final second: String = project();
		Assert.notNull(digest(first));
		Assert.equals(digest(first), digest(second));
		File.saveContent('$second/table.json', '[2]');
		Assert.notEquals(digest(first), digest(second));
		Assert.equals(
			OracleDataFiles.digest(first, '$first/check.hxml', ['$first/table.json' => 'h'], []),
			OracleDataFiles.digest(second, '$second/check.hxml', ['$second/table.json' => 'h'], [])
		);
		CliFixture.removeDir(first);
		CliFixture.removeDir(second);
	}

	/** A git tree that ignores the build's directory does not describe it: every file there counts, `dump` too, and none outside it. */
	@:pin('control')
	@:killer('M-ORACLE-DATA-IGNORED-ROOT')
	public function testAnIgnoredDirectoryIsWalked(): Void {
		final dir: String = repository();
		final root: String = '$dir/ignored';
		sys.FileSystem.createDirectory('$root/dump');
		File.saveContent('$root/check.hxml', '-cp .\n');
		final before: Null<String> = digest(root);
		Assert.notNull(before);
		for (name in ['table.json', 'dump/table.json']) {
			File.saveContent('$root/$name', '[1]');
			Assert.notEquals(before, digest(root), name);
			sys.FileSystem.deleteFile('$root/$name');
		}
		File.saveContent('$dir/table.json', '[2]');
		Assert.equals(before, digest(root));
		CliFixture.removeDir(dir);
	}

	/** A repository nested in the tree is listed as one directory, which no digest covers: the checkout compares with none. */
	public function testANestedRepositoryGivesNoDigest(): Void {
		final dir: String = repository();
		sys.FileSystem.createDirectory('$dir/nested');
		File.saveContent('$dir/nested/table.json', '[1]');
		CliFixture.git('$dir/nested', ['init', '-q']);
		Assert.isNull(digest(dir));
		CliFixture.removeDir(dir);
	}

	/** Without git every file counts at any depth, but not what git and apq keep about the project. */
	public function testATreeWithoutGitIsWalkedWhole(): Void {
		final dir: String = project();
		for (name in ['.git', '.apq', 'deep', 'deep/er']) sys.FileSystem.createDirectory('$dir/$name');
		final before: Null<String> = digest(dir);
		Assert.notNull(before);
		for (kept in ['.git/note', '.apq/note']) {
			File.saveContent('$dir/$kept', 'x');
			Assert.equals(before, digest(dir), kept);
		}
		File.saveContent('$dir/deep/er/table.json', '[1]');
		Assert.notEquals(before, digest(dir));
		Assert.isNull(digest('$dir/absent'), 'a directory that cannot be read gives no digest, not that of the files read so far');
		CliFixture.removeDir(dir);
	}

	/** A tree of few files under very many paths, as linked directories give, and one linked to itself are not compared at all. */
	public function testATreeTooLargeToCompareGivesNoDigest(): Void {
		#if nodejs
		final dir: String = project();
		final levels: Int = 15;
		for (level in 0...levels + 1) sys.FileSystem.createDirectory('$dir/level$level');
		Assert.notNull(digest(dir));
		for (level in 0...levels) for (name in ['a', 'b']) js.node.Fs.symlinkSync('$dir/level${level + 1}', '$dir/level$level/$name');
		Assert.isNull(digest(dir));
		for (level in 0...levels) for (name in ['a', 'b']) sys.FileSystem.deleteFile('$dir/level$level/$name');
		js.node.Fs.symlinkSync(dir, '$dir/loop');
		Assert.isNull(digest(dir));
		sys.FileSystem.deleteFile('$dir/loop');
		Assert.notNull(digest(dir));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-node target');
		#end
	}

	/** In a git tree every file tells two checkouts apart: a tracked one, an untracked one, and one git ignores. */
	@:pin('control')
	@:killer('M-ORACLE-DATA-IGNORED-UNSEEN')
	@:killer('M-ORACLE-DATA-UNTRACKED-UNSEEN')
	public function testAGitTreeGivesEveryFile(): Void {
		final dir: String = repository();
		final before: Null<String> = digest(dir);
		Assert.notNull(before);
		File.saveContent('$dir/table.json', '[2]');
		final edited: Null<String> = digest(dir);
		Assert.notNull(edited);
		Assert.notEquals(before, edited, 'an edited file is another input');
		File.saveContent('$dir/table.json', '[1]');
		Assert.equals(before, digest(dir), 'its first text gives the first digest back');
		for (name in ['new.json', 'ignored.js']) {
			File.saveContent('$dir/$name', '1');
			final added: Null<String> = digest(dir);
			Assert.notNull(added);
			Assert.notEquals(before, added, '$name is another input');
			File.saveContent('$dir/$name', '2');
			Assert.notEquals(added, digest(dir), 'and so is another text of it');
			sys.FileSystem.deleteFile('$dir/$name');
		}
		CliFixture.removeDir(dir);
	}

	/**
	 * What builds and apq make does not tell two checkouts apart where git ignores it: what lies beside a declared output, but of one
	 * beside the sources only the output and the names that extend it, the compiler's `dump`, and the state of apq.
	 */
	@:pin('control')
	@:killer('M-ORACLE-DATA-OUTPUTS-COUNT')
	@:killer('M-ORACLE-DATA-DUMP-COUNTS')
	@:killer('M-ORACLE-DATA-STATE-COUNTS')
	@:killer('M-ORACLE-DATA-OUTPUT-HIDES-ITS-SIBLINGS')
	public function testWhatABuildMakesIsLeftOut(): Void {
		final dir: String = repository();
		final outputs: Array<String> = [
			'$dir/bin/app.js',
			'$dir/out.js',
			'$dir/cpp',
			dir,
			'${haxe.io.Path.directory(dir)}/beyond.js'
		];
		final before: Null<String> = digest(dir, outputs);
		Assert.notNull(before);
		for (name in ['bin/deep', 'cpp/obj', 'dump', '.apq', 'sub/.apq', 'sub/dump']) sys.FileSystem.createDirectory('$dir/$name');
		for (made in [
			'bin/app.js',
			'bin/other.cache',
			'bin/deep/one.txt',
			'out.js',
			'out.js.map',
			'cpp/obj/main.o',
			'dump/decoding_error.txt',
			'.apq/state.json',
			'sub/.apq/state.json'
		]) {
			File.saveContent('$dir/$made', 'made');
			Assert.equals(before, digest(dir, outputs), made);
		}
		for (read in ['bin/build.hxml', 'outer.js', 'binary.js', 'sub/out.js', 'sub/dump/one.txt']) {
			File.saveContent('$dir/$read', 'read');
			final added: Null<String> = digest(dir, outputs);
			Assert.notNull(added);
			Assert.notEquals(before, added, read);
			sys.FileSystem.deleteFile('$dir/$read');
		}
		Assert.notEquals(before, digest(dir), 'a build that declares no output there reads what lies there');
		CliFixture.removeDir(dir);
	}

	/** The builds of one tree asked with one memo read it once: what changes meanwhile is seen by the next memo. */
	public function testAMemoHoldsWhatWasReadOfTheTree(): Void {
		final dir: String = repository();
		final memo: Map<String, String> = [];
		final before: Null<String> = digest(dir, memo);
		Assert.notNull(before);
		File.saveContent('$dir/table.json', '[2]');
		for (name in ['ignored.js', 'new.json']) File.saveContent('$dir/$name', '1');
		Assert.equals(before, digest(dir, memo));
		Assert.notEquals(before, digest(dir));
		CliFixture.removeDir(dir);
	}

	/**
	 * Files of more bytes than a comparison may read give no digest.
	 */
	public function testFilesTooLargeToCompareGiveNoDigest(): Void {
		#if nodejs
		final dir: String = repository();
		File.saveContent('$dir/large.js', '');
		js.node.Fs.truncateSync('$dir/large.js', 65 * 1024 * 1024);
		Assert.isNull(digest(dir));
		js.node.Fs.truncateSync('$dir/large.js', 1024);
		Assert.notNull(digest(dir));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-node target');
		#end
	}

	/** Where git does not name the ignored files to the end, the rest is not known, so the tree is not compared. */
	public function testAListingGitDidNotFinishGivesNoDigest(): Void {
		#if nodejs
		final path: String = Sys.getEnv('PATH') ?? '';
		final dir: String = repository();
		final tools: String = CliFixture.writeTree('oracledata_git', [{
			name: 'git',
			source: '#!/bin/sh\ncase "$$*" in *--ignored*) exit 1;; esac\nPATH="$path" exec git "$$@"\n'
		}]);
		js.node.Fs.chmodSync('$tools/git', 493);
		CliFixture.withEnv('PATH', '$tools:$path', () -> Assert.isNull(digest(dir)));
		Assert.notNull(digest(dir));
		CliFixture.removeDir(tools);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-node target');
		#end
	}

	/** A git tree of more files than a comparison may cover gives no digest, however small they are; what a build made is not counted. */
	public function testAGitTreeOfTooManyFilesGivesNoDigest(): Void {
		final dir: String = repository();
		sys.FileSystem.createDirectory('$dir/ignored');
		for (n in 0...20001) File.saveContent('$dir/ignored/$n', '');
		Assert.isNull(digest(dir));
		Assert.notNull(digest(dir, ['$dir/ignored/made']));
		CliFixture.removeDir(dir);
	}

	private static function digest(root: String, ?outputs: Array<String>, ?memo: Map<String, String>): Null<String> {
		return OracleDataFiles.digest(root, '$root/check.hxml', [], outputs ?? [], memo);
	}

	private static function project(): String {
		return CliFixture.writeTree('oracledata', [
			{ name: 'check.hxml', source: '-cp .\n-main Good\n' },
			{ name: 'table.json', source: '[1]' },
			{ name: '.gitignore', source: '*.js\n*.js.map\nignored/\nbin/*\n!bin/build.hxml\ncpp/\ndump/\n.apq/\n' }
		]);
	}

	/** `project` in a git tree of its own, its files tracked. */
	private static function repository(): String {
		final dir: String = project();
		CliFixture.git(dir, ['init', '-q']);
		CliFixture.git(dir, ['add', '-A']);
		return dir;
	}

}
