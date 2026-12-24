package unit.query;

import anyparse.query.ProjectState;
import unit.cli.CliFixture;
#if (sys || nodejs)
import sys.FileSystem;
import sys.io.File;
#end

/** The per-project state directory (`ProjectState`): where it is and how it keeps itself out of the project's version control. */
@:nullSafety(Strict) final class ProjectStateTest extends Test {

	/** A state directory nobody created (a read-only checkout) is not created by the ignoring, and is no failure to report. */
	@:pin('control')
	@:killer('M-PROJECT-STATE-IGNORES-WHAT-IS-ABSENT')
	public function testAnAbsentStateDirectoryIsLeftAbsent(): Void {
		#if (sys || nodejs)
		final home: String = CliFixture.writeDir('projectstate', []);
		final state: String = ProjectState.dirOf(home);
		Assert.isNull(ProjectState.ignoreItself(state));
		Assert.isFalse(FileSystem.exists(state));
		CliFixture.removeDir(home);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A created one ignores everything in it, itself included; an ignore file already there is the project's. */
	@:pin('control')
	@:killer('M-GENERATE-STATE-NOT-IGNORED')
	@:killer('M-GENERATE-IGNORE-OVERWRITTEN')
	public function testAStateDirectoryIgnoresItselfOnce(): Void {
		#if (sys || nodejs)
		final home: String = CliFixture.writeDir('projectstate', []);
		final state: String = ProjectState.dirOf(home);
		FileSystem.createDirectory(state);
		Assert.isNull(ProjectState.ignoreItself(state));
		Assert.equals('*\n', File.getContent('$state/.gitignore'));
		File.saveContent('$state/.gitignore', 'lock\n');
		Assert.isNull(ProjectState.ignoreItself(state));
		Assert.equals('lock\n', File.getContent('$state/.gitignore'));
		CliFixture.removeDir(home);
		#else
		Assert.pass('non-sys target');
		#end
	}

}
