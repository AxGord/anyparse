package unit.cli;

import anyparse.query.Cli;

/** What `apq oracle --help` promises about the rejections `lint --fix` recorded. */
@:nullSafety(Strict) final class OracleCommandHelpTest extends Test {

	/** The page says that they stand, until when, and which flag drops them. */
	@:pin('control')
	@:killer('M-ORACLE-HELP-FORGETS-REJECTS-FLAG')
	public function testTheHelpSaysWhatBecomesOfRecordedRejections(): Void {
		#if nodejs
		final page: String = CliFixture.captureStdout(() -> Cli.run(['oracle', '--help']));
		Assert.stringContains(
			'The rejections `apq lint --fix` recorded for this project stand (a candidate\n'
			+ 'fix the compiler refused is skipped on later runs while its file, the files\nthe errors named and the build inputs are '
			+ 'unchanged). --forget-rejects drops\nthem: use it after repairing a cause the compiler errors did not name.\n',
			page
		);
		Assert.stringContains(
			'Options:\n  --forget-rejects  Drop the recorded fix rejections of this project first\n  -h, --help        Show this help\n',
			page
		);
		Assert.stringContains('Usage: apq oracle [options] <scope>\n', page);
		#else
		Assert.pass('non-node target');
		#end
	}

}
