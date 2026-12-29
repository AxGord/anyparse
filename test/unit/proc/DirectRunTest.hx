package unit.proc;

/** Which jobs `ProcessSpawn` runs in this process, with no process driver between: a driver is a whole node start for each. */
@:nullSafety(Strict) final class DirectRunTest extends Test {

	/** A tool asked only for its version is a short program; the same tool at work, and a job that names no program, is not. */
	@:pin('control')
	@:killer('M-VERSION-QUESTION-NOT-SHORT')
	public function testAToolAskedForItsVersionIsAShortProgram(): Void {
		Assert.isTrue(ProcessSpawn.isShort({ cmd: 'haxe', args: ['-version'] }));
		Assert.isTrue(ProcessSpawn.isShort({ cmd: 'node', args: ['--version'] }));
		Assert.isFalse(ProcessSpawn.isShort({ cmd: 'haxe', args: ['build.hxml'] }));
		Assert.isFalse(ProcessSpawn.isShort({ cmd: 'haxe', args: ['-version', 'build.hxml'] }));
		Assert.isFalse(ProcessSpawn.isShort({ cmd: 'node', args: ['bin/dev.js', '--version'] }));
		Assert.isFalse(ProcessSpawn.isShort({ args: ['-version'] }));
	}

	/** One job that asks nothing of the driver is a child of this process itself. */
	@:pin('guard')
	public function testAJobThatNeedsNoDriverIsAChildOfThisProcess(): Void {
		#if nodejs
		final run: ProcessRun = ProcessSpawn.runAll([{ cmd: 'node', args: ['-p', 'process.ppid'] }], 1024, 1)[0];
		Assert.equals(js.Node.process.pid, Std.parseInt(run.out), run.failure);
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

}
