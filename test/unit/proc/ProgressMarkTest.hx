package unit.proc;

import devkit.TempDir;

/** The mark a job's progress file is read against: where the file stood before the job started, not after. */
@:nullSafety(Strict) final class ProgressMarkTest extends Test {

	/** The byte cap on each stream, far past what the job here prints. */
	private static inline final ROOMY: Int = 1024 * 1024;

	/**
	 * A job that writes its progress file at once and then falls silent has moved, so its silence is cut. Naming a `groupFile`
	 * makes the driver list the job's process right after the spawn, which gives the job time to write before anything the
	 * driver reads later.
	 */
	@:pin('control')
	@:killer('M-PROGRESS-MARK-AFTER-SPAWN')
	public function testAMoveRightAfterTheSpawnCounts(): Void {
		#if nodejs
		TempDir.with(dir -> {
			final run: ProcessRun = ProcessSpawn.runDriven([{
				args: [],
				cwd: dir.path,
				shell: 'printf row-one > progress; exec sleep 30',
				groupFile: dir.file('group'),
				idle: 500,
				progress: dir.file('progress'),
				awaitProgress: true,
				timeout: 8000
			}], ROOMY, 1)[0];
			Assert.isNull(run.status);
			Assert.stringContains('last started: row-one', run.failure);
		});
		#else
		Assert.pass('the process driver needs the node target');
		#end
	}

}
