package unit.dev;

import dev.MutationFixtureFile;
import dev.MutationFixtureReport;
import sys.io.File;

/** The fixture report a mutated test runner writes about its own run, `dev.MutationFixtureFile`. */
@:nullSafety(Strict) final class MutationFixtureFileTest extends Test {

	/** The compact document is the one the engine's own JSON writer prints; the Doc writer spells strings through `JsonText`. */
	@:pin('control')
	@:killer('M-FIXTURE-REPORT-DOC-WRITER')
	public function testAReportIsWrittenByTheEnginesOwnWriter(): Void {
		TempDir.with(dir -> {
			final report: MutationFixtureReport = {
				runs: [{
					executed: 1,
					assertions: 2,
					successes: 1,
					failures: 1,
					errors: 0,
					warnings: 0,
					ok: false,
					noTests: false,
					fixtures: [{
						name: 'unit.A.testB',
						diagnostics: ['    line: 3, expected "\\ud83d" but it is "x"']
					}]
				}]
			};
			final log: String = dir.file('F.log');
			MutationFixtureFile.save(log + MutationFixtureFile.SUFFIX, report);
			Assert.equals(
				'{"runs":[{"executed":1,"assertions":2,"successes":1,"failures":1,"errors":0,"warnings":0,"ok":false,"noTests":false,'
				+ '"fixtures":[{"name":"unit.A.testB","diagnostics":["    line: 3, expected \\"\\\\ud83d\\" but it is \\"x\\""]}]}]}',
				File.getContent(log + MutationFixtureFile.SUFFIX)
			);
			Assert.same(report, MutationFixtureFile.read(log));
		});
	}

}
