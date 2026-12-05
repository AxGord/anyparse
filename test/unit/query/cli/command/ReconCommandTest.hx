package unit.query.cli.command;

import anyparse.query.cli.command.ReconCommand;

/** `ReconCommand.reconNormalizeLocus`: an identifier longer than four characters collapses to `_`, a short one stays. */
class ReconCommandTest extends Test {

	@:access(anyparse.query.cli.command.ReconCommand.reconNormalizeLocus)
	public function testALongIdentifierCollapsesAndAShortOneStays(): Void {
		Assert.equals(ReconCommand.reconNormalize('_ + ab1'), ReconCommand.reconNormalizeLocus('longName + ab1'));
		Assert.equals(ReconCommand.reconNormalize('_x._'), ReconCommand.reconNormalizeLocus('_x.Value9'));
	}

}
