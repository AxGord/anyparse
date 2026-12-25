package unit.cli;

import anyparse.query.Cli;
#if nodejs
import sys.io.File;
#end

/**
 * `apq changed` over a commit that only drops a blank line below a declaration, and over the same range read the other way
 * round: the class is `layout` both times and no declaration is named.
 */
@:nullSafety(Strict) class ChangedBlankLineTest extends Test {

	public function testABlankLineAloneIsLayoutInBothDirections(): Void {
		#if nodejs
		final spaced: String = 'typedef A = { x: Int }\n\ntypedef B = { y: Int }\n';
		final root: String = CliFixture.writeTree('apq_changed_blank', [{ name: 'A.hx', source: spaced }]);
		CliFixture.git(root, ['init', '-q']);
		CliFixture.git(root, ['add', '-A']);
		CliFixture.git(root, ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'base']);
		File.saveContent('$root/A.hx', 'typedef A = { x: Int }\ntypedef B = { y: Int }\n');
		CliFixture.git(root, ['add', '-A']);
		CliFixture.git(root, ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'tip']);
		final removed: String = CliFixture.inDir(root, ['changed', 'HEAD~1..HEAD']);
		final added: String = CliFixture.inDir(root, ['changed', 'HEAD..HEAD~1']);
		CliFixture.removeDir(root);
		Assert.isTrue(removed.indexOf('M A.hx  layout\n') >= 0, removed);
		Assert.isTrue(added.indexOf('M A.hx  layout\n') >= 0, added);
		#else
		Assert.pass('a git child process needs the nodejs target');
		#end
	}

	/** The help's `layout` entry says which blank lines are left out of the comparison and which are not. */
	public function testTheHelpSaysWhichBlankLinesAreLayout(): Void {
		#if nodejs
		final page: String = CliFixture.captureStdout(() -> Cli.run(['changed', '--help']));
		final entry: String = '  layout        the writer emits the same text for both versions, blank lines aside unless a\n'
			+ '                comment, a literal or another leaf node holds them (the separator between\n'
			+ '                two shell commands is such a leaf)\n';
		Assert.isTrue(page.indexOf(entry) >= 0, page);
		#else
		Assert.pass('capturing the help page needs the nodejs target');
		#end
	}

}
