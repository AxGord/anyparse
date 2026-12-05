package unit;

import dev.Binaries;
import devkit.Cmd.cmd;
import devkit.NarrowBuild;
import devkit.Result;
import devkit.TempDir;
import sys.io.File;
import testkit.MutantRecords;
import unit.cli.CliFixture;
import utest.Assert;
import utest.Test;

/**
 * The mutant ledger check of `testkit.TestDiscovery`, through the compiler itself: a build pointed at a ledger directory
 * (`MutantRecords.DIRECTORY_DEFINE`) stops, naming each record whose type is no module of the classpath, whose type declares no
 * such method, or whose document is not its package's, and passes a ledger whose every record addresses a live member.
 */
@:nullSafety(Strict) final class TestDiscoveryMutantsTest extends Test {

	/** A test class that needs none of the harness beyond the runner, so the build stays small. */
	private static final HOST: String = 'unit.devkit.NarrowBuildTest';

	private static final LIVE: String = record('anyparse.query.PackageDocuments', 'documentFor');

	@:pin('guard')
	public function testABuildRefusesARecordWhoseTypeOrMemberIsGone(): Void {
		TempDir.with(dir -> {
			final ledger: String = dir.file('ledger');
			sys.FileSystem.createDirectory(ledger);
			File.saveContent('$ledger/anyparse.query.json', document([LIVE, record('anyparse.query.PackageDocuments', 'noSuchMethod')]));
			File.saveContent('$ledger/no.such.json', document([record('no.such.Module', 'run')]));
			File.saveContent('$ledger/misplaced.json', document([record('anyparse.query.RegistryFiles', 'of')]));
			final built: Result = build(ledger, dir.file('refused.js'));
			Assert.isFalse(built.ok, 'a ledger holding records of gone code stops the build');
			final said: String = built.err + built.out;
			Assert.stringContains(
				'anyparse.query.PackageDocuments#noSuchMethod, and anyparse.query.PackageDocuments declares no such method', said
			);
			Assert.stringContains('no.such.Module#run, and no module of that path is on the classpath', said);
			Assert.stringContains('dev mutant-accept --drop no.such.Module#run@Lt:0 --operator lt-to-lte', said);
			Assert.stringContains('misplaced.json', said);
			Assert.equals(-1, said.indexOf('PackageDocuments#documentFor'), 'a live record is not named');
		});
	}

	@:pin('guard')
	public function testABuildPassesALedgerOfLiveMembers(): Void {
		TempDir.with(dir -> {
			final ledger: String = dir.file('ledger');
			sys.FileSystem.createDirectory(ledger);
			File.saveContent('$ledger/anyparse.query.json', document([LIVE]));
			final built: Result = build(ledger, dir.file('passed.js'));
			Assert.isTrue(built.ok, built.err + built.out);
		});
	}

	private static function build(ledger: String, output: String): Result {
		final narrow: String = NarrowBuild.define([HOST]);
		return cmd('haxe test-js-common.hxml ${Binaries.CODEGEN} -D $narrow -D ${MutantRecords.DIRECTORY_DEFINE}=$ledger -js $output')
			.at(CliFixture.repoRoot())
			.run();
	}

	private static function document(records: Array<String>): String {
		return '{"mutants": [${records.join(', ')}]}';
	}

	private static function record(type: String, member: String): String {
		return '{"type": "$type", "member": "$member'
			+ '", "operator": "lt-to-lte", "site": "Lt:0", "hash": "0", "reason": "does not matter here"}';
	}

}
