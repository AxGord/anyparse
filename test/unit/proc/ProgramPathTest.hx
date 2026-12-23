package unit.proc;

import anyparse.proc.ProgramPath;
import devkit.TempDir;
import js.Node;
import js.node.Fs.Fs;
import sys.FileSystem;
import sys.io.File;

/** The lookup of a program over PATH directories made for it; the ones of Windows hold files whose names hold a backslash. */
@:nullSafety(Strict) final class ProgramPathTest extends Test {

	@:pin('control')
	@:killer('M-RUN-DIRECTORY-AS-PROGRAM', 'M-PROGRAM-PATH-EMPTY-ENTRY')
	public function testAProgramIsTheFirstFileOfItsNameOnPath(): Void {
		looking(dir -> {
			for (sub in ['a/tool', 'b', 'c']) FileSystem.createDirectory(dir.file(sub));
			for (name in ['b/tool', 'c/tool']) file(dir.file(name), '755');
			final path: String = ['', dir.file('a'), dir.file('b/'), dir.file('c')].join(':');
			Assert.equals(dir.file('b/tool'), ProgramPath.find('tool', false, env(path)));
			Assert.isNull(ProgramPath.find('other', false, env(path)));
			Assert.isNull(ProgramPath.find(dir.file('b/tool').substr(1), false, env('')), 'an empty entry is not the root');
		});
	}

	/** A shell goes on to the next directory when it may not run the file of the first; Windows has no such mode. */
	@:pin('control')
	@:killer('M-PROGRAM-PATH-MODE-UNREAD', 'M-PROGRAM-PATH-MODE-ON-WINDOWS')
	public function testAFileThatIsNotExecutableIsPassedOver(): Void {
		looking(dir -> {
			for (sub in ['a', 'b']) FileSystem.createDirectory(dir.file(sub));
			file(dir.file('a/tool'), '644');
			Assert.isNull(ProgramPath.find('tool', false, env(dir.file('a'))));
			file(dir.file('b/tool'), '755');
			Assert.equals(dir.file('b/tool'), ProgramPath.find('tool', false, env('${dir.file('a')}:${dir.file('b')}')));
			final batch: String = '${dir.file('a')}\\tool.cmd';
			file(batch, '644');
			Assert.equals(batch, ProgramPath.find('tool', true, env(dir.file('a'))));
		});
	}

	@:pin('control')
	@:killer('M-RUN-PATHEXT-UNREAD')
	public function testAWindowsProgramHasAnEndingOfPathext(): Void {
		looking(dir -> {
			for (sub in ['b', 'c']) FileSystem.createDirectory(dir.file(sub));
			final early: String = '${dir.file('b')}\\tool';
			for (name in ['$early.bat', '$early.cmd', '${dir.file('c')}\\tool.exe']) file(name, '644');
			final path: String = '${dir.file('b')};${dir.file('c')}';
			Assert.equals('$early.bat', ProgramPath.find('tool', true, env(path)));
			Assert.equals('$early.cmd', ProgramPath.find('tool', true, env(path, '.EXE;.CMD')));
		});
	}

	/** The programs behind the first one are answered too: the first may be a wrapper that hands its work to the next. */
	@:pin('control')
	@:killer('M-PROGRAM-PATH-FIRST-ONLY')
	public function testEveryProgramOfTheNameIsAnsweredInPathOrder(): Void {
		looking(dir -> {
			for (sub in ['a', 'b', 'c']) FileSystem.createDirectory(dir.file(sub));
			for (name => mode in ['a/tool' => '755', 'b/tool' => '644', 'c/tool' => '755']) file(dir.file(name), mode);
			final path: String = [ for (sub in ['a', 'b', 'c']) dir.file(sub) ].join(':');
			Assert.same([dir.file('a/tool'), dir.file('c/tool')], ProgramPath.all('tool', false, env(path)));
			Assert.same([], ProgramPath.all('other', false, env(path)));
		});
	}

	/** Windows never runs a file with no ending: a blank entry of PATHEXT is no ending, and a blank PATHEXT is an unset one. */
	@:pin('control')
	@:killer('M-PROGRAM-PATH-BLANK-ENDING')
	public function testABlankEndingOfPathextRunsNothing(): Void {
		looking(dir -> {
			final tool: String = '${dir.file('b')}\\tool';
			FileSystem.createDirectory(dir.file('b'));
			for (name in [tool, '$tool.exe', '$tool.cmd']) file(name, '644');
			Assert.same(['$tool.cmd'], ProgramPath.all('tool', true, env(dir.file('b'), '.CMD;')));
			Assert.same(['$tool.exe', '$tool.cmd'], ProgramPath.all('tool', true, env(dir.file('b'), ' ')));
		});
	}

	/** `body` over a scratch directory, where the machine has execute bits and takes a backslash into a file's name. */
	private static function looking(body: (dir: TempDir) -> Void): Void {
		if (Node.process.platform == 'win32')
			Assert.pass('the files of these PATH directories cannot be made on Windows');
		else
			TempDir.with(body);
	}

	private static function file(path: String, mode: String): Void {
		File.saveContent(path, '');
		Fs.chmodSync(path, mode);
	}

	private static function env(path: String, ?endings: String): (name: String) -> Null<String> {
		return name -> name == 'PATH' ? path : endings;
	}

}
