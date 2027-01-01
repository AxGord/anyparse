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
			'  --forget-rejects  Drop the recorded fix rejections of this project first\n  -h, --help        Show this help\n', page
		);
		Assert.stringContains('Usage: apq oracle [options] <scope>\n', page);
		#else
		Assert.pass('non-node target');
		#end
	}

	/** The page says when a `--facts` run compiles nothing, which the plain command never does. */
	@:pin('control')
	@:killer('M-ORACLE-HELP-SILENT-ON-STORED-FACTS')
	public function testTheHelpSaysWhenAFactsRunCompilesNothing(): Void {
		#if nodejs
		final page: String = CliFixture.captureStdout(() -> Cli.run(['oracle', '--help']));
		Assert.stringContains(
			'Without --facts the compiler ALWAYS runs here, and no flag records a verdict\nnobody observed. The scope only locates', page
		);
		Assert.stringContains(
			'With --facts each configuration is compiled ONCE for its verdict and for the\n'
			+ 'typed facts the checks of `apq lint` ask, and the facts are stored, so a lint\nof the unchanged tree compiles neither. A '
			+ 'configuration whose facts an earlier\nrun stored for this very input is not compiled again: its verdict is the one\n'
			+ 'that compile observed. One whose facts compile fails is typechecked plainly,\nso its verdict and errors are those of a run '
			+ 'without the flag.\nThe exception is a build whose one compile cannot answer for both, such as an\nhxml of several arms '
			+ '(`--next`): its facts are not stored, so it is compiled\nagain for its verdict, on every --facts run and by a lint that '
			+ 'asks the facts.\n\nOptions:\n  --facts           Store the typed facts with the verdicts, from one compile\n',
			page
		);
		#else
		Assert.pass('non-node target');
		#end
	}

}
