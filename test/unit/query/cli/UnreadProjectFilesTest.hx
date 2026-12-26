package unit.query.cli;

import anyparse.query.FileIdentity;
import anyparse.query.cli.UnreadProjectFiles;
import unit.cli.CliFixture;

/** `UnreadProjectFiles`: the sources under a project's directory a run left unread, and the directories that are no part of it. */
@:nullSafety(Strict) class UnreadProjectFilesTest extends Test {

	@:pin('control')
	@:killer('M-UNREAD-HELD-FILES-KEPT')
	public function testAFileTheRunReadIsLeftOut(): Void {
		Assert.same(['tools/Outer.hx'], unread([file('src/Base.hx'), file('tools/Outer.hx'), file('tools/note.txt')], ['src/Base.hx']));
	}

	@:pin('control')
	@:killer('M-UNREAD-HIDDEN-WALKED')
	public function testHiddenAndInstalledDirectoriesAreNoPartOfTheProject(): Void {
		Assert.same(['tools/Outer.hx'], unread([
			file('tools/Outer.hx'),
			file('.backup/Outer.hx'),
			file('tools/.cache/Outer.hx'),
			file('node_modules/pkg/Outer.hx')
		], []));
	}

	@:pin('control')
	@:killer('M-UNREAD-NESTED-REPO-WALKED')
	public function testARepositoryInsideTheProjectIsItsOwn(): Void {
		Assert.same(['tools/Outer.hx'], unread([
			file('.git/HEAD'),
			file('tools/Outer.hx'),
			file('vendor/lib/.git/HEAD'),
			file('vendor/lib/Lib.hx')
		], []));
	}

	/** A link back up the tree ends the walk: the project's files are listed once, by the shortest way to them. */
	@:pin('control')
	@:killer('M-UNREAD-LINK-CYCLE-WALKED')
	public function testALinkBackUpTheTreeIsWalkedOnce(): Void {
		#if nodejs
		final dir: String = CliFixture.writeTree('unreadlink', [file('tools/Outer.hx')]);
		js.node.Fs.symlinkSync(dir, '$dir/tools/up');
		Assert.same(['tools/Outer.hx'], readUnder(dir, []));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('no link is made on this target');
		#end
	}

	@:pin('control')
	@:killer('M-UNREAD-UNREADABLE-KEPT')
	public function testADirectoryNamedLikeASourceIsNoSource(): Void {
		Assert.same(['tools/Outer.hx'], unread([file('tools/Outer.hx'), file('tools/Odd.hx/note.txt')], []));
	}

	/** The first file spelling a name is the one a decline quotes, so the order is that of the paths on every host. */
	@:pin('control')
	@:killer('M-UNREAD-UNORDERED')
	public function testTheFilesComeInTheOrderOfTheirPaths(): Void {
		Assert.same(
			['tools-old/B.hx', 'tools/A.hx', 'tools/z/Z.hx'], unread([file('tools/A.hx'), file('tools/z/Z.hx'), file('tools-old/B.hx')], [])
		);
	}

	private function file(name: String): { name: String, source: String } {
		return { name: name, source: 'class A {}\n' };
	}

	/** The files `UnreadProjectFiles.read` names in a project of `files` whose run held `held`. */
	private function unread(files: Array<{ name: String, source: String }>, held: Array<String>): Array<String> {
		final dir: String = CliFixture.writeTree('unread', files);
		final out: Array<String> = readUnder(dir, held);
		CliFixture.removeDir(dir);
		return out;
	}

	private function readUnder(dir: String, held: Array<String>): Array<String> {
		final known: Array<String> = held.map(name -> FileIdentity.realPath('$dir/$name'));
		return UnreadProjectFiles.read('haxe', [dir], id -> known.contains(id), FileIdentity.realPath).map(entry -> entry.file);
	}

}
