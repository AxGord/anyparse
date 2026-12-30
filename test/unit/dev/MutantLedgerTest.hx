package unit.dev;

import anyparse.query.QueryNode;
import dev.MutantLedger;
import dev.MutantSite;
import devkit.Args.UsageError;
import haxe.ds.Either;
import sys.FileSystem;
import sys.io.File;
import testkit.MutantRecords;

using Lambda;
using StringTools;

/**
 * The mutant ledger over a synthetic tree: an accepted survivor is recorded with the hash of the node it changed, and a
 * record whose member is gone or whose node was edited is reported; and over the real tree, where every record still
 * describes the code (the suite's half of the build's member-gone check); and through the command line.
 */
@:nullSafety(Strict) final class MutantLedgerTest extends Test {

	private static final REASON: String = 'the guard repeats the check the caller already made on every path';

	private static final SOURCE: String =
		'package fx;\n\nclass Sample {\n\n\tpublic function check(a: Int, b: Int): Bool {\n\t\treturn a < b && b < 3;\n\t}\n\n}\n';

	public function testTheSiteAddressRoundTripsAndAMalformedOneIsRefused(): Void {
		final address: MutantAddress = { type: 'fx.Sample', member: 'check', site: 'Lt:1' };
		Assert.equals('fx.Sample#check@Lt:1', MutantSite.spell(address));
		Assert.same(address, right(MutantSite.parse('fx.Sample#check@Lt:1')));
		for (bad in [
			'fx.Sample',
			'fx.Sample#check',
			'fx.Sample#check@Lt',
			'fx.Sample#check@Lt:x',
			'fx.Sample#check@Lt:-1',
			'#check@Lt:1'
		]) Assert.isTrue(MutantSite.parse(bad).match(Left(_)), bad);
	}

	public function testASiteIsTheNthNodeOfItsKindInDocumentOrder(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			final first: QueryNode = right(MutantSite.node(dir.path, site('Lt:0'), []));
			final second: QueryNode = right(MutantSite.node(dir.path, site('Lt:1'), []));
			Assert.notEquals(MutantSite.hash(first), MutantSite.hash(second), 'a < b and b < 3 are two nodes');
			Assert.isTrue(MutantSite.node(dir.path, site('Lt:2'), []).match(Left(_)), 'a third < is no node');
			Assert.isTrue(MutantSite.node(dir.path, { type: 'fx.Sample', member: 'gone', site: 'Lt:0' }, []).match(Left(_)));
			Assert.isTrue(MutantSite.node(dir.path, { type: 'fx.Missing', member: 'check', site: 'Lt:0' }, []).match(Left(_)));
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-HASH-IGNORES-KIND')
	public function testTheHashIgnoresLayoutAndCommentsAndFollowsTheNodesMeaning(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			final before: String = hashAt(dir.path, 'Lt:1');
			plant(dir.path, SOURCE.replace('b < 3', 'b   <   /* the bound */ 3'));
			Assert.equals(before, hashAt(dir.path, 'Lt:1'), 'spacing and a comment are not the node');
			plant(dir.path, SOURCE.replace('b < 3', 'b < 4'));
			Assert.notEquals(before, hashAt(dir.path, 'Lt:1'), 'another literal is another node');
			plant(dir.path, SOURCE.replace('b < 3', 'b <= 3'));
			Assert.notEquals(before, hashAt(dir.path, 'LtEq:0'), 'another operator is another node');
		});
	}

	public function testAcceptWritesOneRecordIntoThePackagesDocumentAndListsIt(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			final document: String = right(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON));
			Assert.equals('test/testkit/mutants/fx.json', document);
			final table: MutantTable = MutantRecords.parseDirectory('${dir.path}/test/testkit/mutants');
			Assert.same([], table.errors);
			Assert.equals(1, table.records.length);
			final record: AcceptedMutant = table.records[0];
			Assert.equals('fx.Sample', record.type);
			Assert.equals('check', record.member);
			Assert.equals('lt-to-lte', record.mutator);
			Assert.equals('Lt:1', record.site);
			Assert.equals(REASON, record.reason);
			Assert.equals(hashAt(dir.path, 'Lt:1'), record.hash);
			final listed: String = MutantLedger.listing(MutantLedger.read(dir.path));
			Assert.stringContains('fx.Sample#check@Lt:1  lt-to-lte', listed);
			Assert.stringContains(REASON, listed);
			Assert.same([], MutantLedger.complaints(dir.path));
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:0', 'lt-to-lte', REASON).match(Right(_)));
			Assert.equals(2, MutantLedger.read(dir.path).length, 'a second record joins the document');
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-REASON-UNCHECKED')
	@:killer('M-MUTANT-DUPLICATE-ACCEPTED')
	public function testAnAcceptanceThatSaysNothingOrRepeatsARecordIsRefused(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			Assert.isTrue(
				MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', 'equivalent').match(Left(_)), 'a label is no reason'
			);
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', ' ', REASON).match(Left(_)), 'no operator');
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:7', 'lt-to-lte', REASON).match(Left(_)), 'no such node');
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check', 'lt-to-lte', REASON).match(Left(_)), 'no site');
			Assert.isFalse(FileSystem.exists('${dir.path}/test/testkit/mutants'), 'a refusal writes nothing');
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)));
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Left(_)), 'twice');
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-gt', REASON).match(Right(_)), 'another operator');
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-HASH-NOT-COMPARED')
	public function testARecordWhoseNodeWasEditedOrWhoseMemberIsGoneIsReported(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)));
			plant(dir.path, SOURCE.replace('a < b', 'a < b + 1'));
			Assert.same([], MutantLedger.complaints(dir.path), 'an edit elsewhere in the member leaves the record');
			plant(dir.path, SOURCE.replace('b < 3', 'b < 4'));
			final edited: Array<String> = MutantLedger.complaints(dir.path);
			Assert.equals(1, edited.length);
			Assert.stringContains('the site changed since it was accepted', edited[0]);
			plant(dir.path, SOURCE.replace('check', 'verify'));
			final gone: Array<String> = MutantLedger.complaints(dir.path);
			Assert.equals(1, gone.length);
			Assert.stringContains('fx.Sample#check@Lt:1', gone[0]);
			Assert.stringContains('"FnMember:check"', gone[0]);
		});
	}

	public function testARecordKeptInAnotherPackagesDocumentIsReported(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)));
			final directory: String = '${dir.path}/test/testkit/mutants';
			FileSystem.rename('$directory/fx.json', '$directory/other.json');
			final found: Array<String> = MutantLedger.complaints(dir.path);
			Assert.equals(1, found.length);
			Assert.stringContains('belongs in fx.json', found[0]);
			Assert.equals(1, MutantRecords.parseDirectory(directory).errors.length, 'the build reads the same misplacement');
		});
	}

	public function testEveryRecordOfTheRealLedgerStillDescribesTheCode(): Void {
		Assert.same([], MutantLedger.complaints('.'));
		Assert.same([], MutantRecords.parseDirectory('test/testkit/${MutantRecords.DIRECTORY}').errors);
	}

	@:pin('control')
	@:killer('M-MUTANT-STALE-NOT-REPLACED')
	public function testAcceptingARetiredSurvivorAgainReplacesItsRecord(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)));
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:0', 'lt-to-lte', REASON).match(Right(_)));
			plant(dir.path, SOURCE.replace('b < 3', 'b < 4'));
			Assert.equals(1, MutantLedger.complaints(dir.path).length, 'the edited site retires its record');
			final again: String = 'the new bound still leaves the equal case unreachable from every caller';
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', again).match(Right(_)));
			final entries: Array<MutantEntry> = MutantLedger.read(dir.path);
			Assert.equals(2, entries.length, 'the record is replaced, not added beside the retired one');
			Assert.same([again], [ for (entry in entries) if (entry.record.site == 'Lt:1') entry.record.reason ]);
			Assert.same([], MutantLedger.complaints(dir.path));
			Assert.isTrue(
				MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', again).match(Left(_)),
				'a matching record is not replaced'
			);
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-DROP-KEEPS-RECORD')
	public function testADroppedRecordLeavesItsDocumentAndTheLedgerStaysUsable(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:0', 'lt-to-lte', REASON).match(Right(_)));
			Assert.isTrue(MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)));
			plant(dir.path, SOURCE.replace('check', 'verify'));
			Assert.equals(2, MutantLedger.complaints(dir.path).length, 'both records lost their member');
			Assert.isTrue(MutantLedger.forget(dir.path, 'fx.Sample#check@Lt:0', 'lt-to-lte').match(Right(_)));
			Assert.same(['Lt:1'], MutantLedger.read(dir.path).map(entry -> entry.record.site), 'the other record stays');
			Assert.isTrue(
				MutantLedger.forget(dir.path, 'fx.Sample#check@Lt:0', 'lt-to-lte').match(Left(_)), 'a dropped record is not there to drop'
			);
			Assert.isTrue(MutantLedger.forget(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte').match(Right(_)));
			Assert.same([], MutantLedger.read(dir.path), 'the document holds no record');
			Assert.same([], MutantLedger.complaints(dir.path));
			plant(dir.path, SOURCE);
			Assert.isTrue(
				MutantLedger.accept(dir.path, 'fx.Sample#check@Lt:1', 'lt-to-lte', REASON).match(Right(_)),
				'an emptied document takes a record'
			);
			Assert.equals(1, MutantLedger.read(dir.path).length);
		});
	}

	@:pin('control')
	@:killer('M-MUTANT-MAIN-EXIT-LOST')
	public function testTheCommandLineAcceptsListsVerifiesAndDrops(): Void {
		TempDir.with(dir -> {
			plant(dir.path, SOURCE);
			final repo: Array<String> = ['--repo', dir.path];
			final site: String = 'fx.Sample#check@Lt:1';
			Assert.equals(0, MutantLedger.main([site, '--operator', 'lt-to-lte', '--reason', REASON].concat(repo)), 'accept');
			Assert.equals(1, MutantLedger.read(dir.path).length, 'the record is written');
			Assert.raises(() -> MutantLedger.main([site, '--reason', REASON].concat(repo)), UsageError);
			Assert.raises(() -> MutantLedger.main([site, '--operator', 'lt-to-lte'].concat(repo)), UsageError);
			Assert.raises(
				() -> MutantLedger.main([site, '--operator', 'lt-to-lte', '--reason', REASON, '--bogus'].concat(repo)), UsageError
			);
			Assert.raises(() -> MutantLedger.main([site, '--operator', 'x', '--drop', '--reason', REASON].concat(repo)), UsageError);
			Assert.equals(
				1, MutantLedger.main([site, '--operator', 'lt-to-lte', '--reason', REASON].concat(repo)), 'a taken record is refused'
			);
			final listed: MutantRun = MutantLedger.run(['--list'].concat(repo));
			Assert.equals(0, listed.code);
			Assert.stringContains('fx.Sample#check@Lt:1  lt-to-lte', listed.out);
			Assert.equals(0, MutantLedger.main(['--verify'].concat(repo)), 'a clean ledger');
			plant(dir.path, SOURCE.replace('b < 3', 'b < 4'));
			Assert.equals(1, MutantLedger.main(['--verify'].concat(repo)), 'a stale ledger');
			Assert.stringContains('--drop fx.Sample#check@Lt:1 --operator lt-to-lte', MutantLedger.run(['--verify'].concat(repo)).out);
			Assert.stringContains('--drop', MutantLedger.USAGE);
			Assert.equals(0, MutantLedger.main([site, '--operator', 'lt-to-lte', '--drop'].concat(repo)), 'drop');
			Assert.equals(0, MutantLedger.read(dir.path).length);
			Assert.equals(1, MutantLedger.main([site, '--operator', 'lt-to-lte', '--drop'].concat(repo)), 'nothing left to drop');
		});
	}

	private static function plant(root: String, source: String): Void {
		for (part in ['src', 'src/fx']) if (!FileSystem.exists('$root/$part')) FileSystem.createDirectory('$root/$part');
		File.saveContent('$root/src/fx/Sample.hx', source);
	}

	private static function site(text: String): MutantAddress {
		return { type: 'fx.Sample', member: 'check', site: text };
	}

	private static function hashAt(root: String, text: String): String {
		return MutantSite.hash(right(MutantSite.node(root, site(text), [])));
	}

	private static function right<T>(result: Either<String, T>): T {
		return switch result {
			case Left(message): throw message;
			case Right(value): value;
		}
	}

}
