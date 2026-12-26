package unit.dev;

import dev.LandCloud;
import dev.Repo;
import devkit.Command;
import devkit.Result;
import sys.FileSystem;
import sys.io.File;

/**
 * `tools/cloud/setup.sh`, as far as a machine that is not a cloud one can hold it: bash reads it whole, and it refuses
 * before it touches anything. What it installs is seen only on a throwaway Linux machine.
 */
@:nullSafety(Strict) final class CloudSetupScriptTest extends Test {

	@:pin('guard')
	public function testBashReadsTheWholeScript(): Void {
		final run: Result = Command.of(['bash', '-n', script()]).run();
		Assert.isTrue(run.ok, run.err);
	}

	/** Both halves of the guard. The stand-ins on PATH make the answer the same on every machine, a cloud one included. */
	@:pin('guard')
	public function testItRefusesAMachineThatIsNotLinuxUnderRoot(): Void {
		refuses('Darwin', '0');
		refuses('Linux', '1000');
	}

	/** A land that refuses a gate of another node sends the reader to this one line. */
	@:pin('guard')
	public function testTheNodeVersionIsPinnedUnderTheNameALandGives(): Void {
		Assert.stringContains('\nreadonly ${LandCloud.NODE_PIN}=v', File.getContent(script()));
	}

	private function refuses(system: String, user: String): Void {
		TempDir.with(dir -> {
			standIn(dir.file('uname'), system);
			standIn(dir.file('id'), user);
			final path: String = Sys.getEnv('PATH') ?? '';
			final run: Result = Command.of(['bash', script()])
				.env('PATH', '${dir.path}:$path')
				.env('HOME', dir.path)
				.run();
			Assert.equals(1, run.status);
			Assert.stringContains('cloud-setup: refused', run.err);
			Assert.equals('', run.out);
			Assert.isFalse(FileSystem.exists(dir.file('.claude')), 'the pool config is not written');
		});
	}

	private function standIn(path: String, answer: String): Void {
		File.saveContent(path, '#!/bin/sh\necho $answer\n');
		Command.of(['chmod', '+x', path]).check();
	}

	private function script(): String {
		return '${Repo.ofScript() ?? '.'}/${LandCloud.SETUP}';
	}

}
