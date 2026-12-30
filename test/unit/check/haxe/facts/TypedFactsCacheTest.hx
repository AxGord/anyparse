package unit.check.haxe.facts;

import anyparse.check.haxe.facts.TypedFactsCache;
import anyparse.check.haxe.oracle.CompilerOracle;
import anyparse.check.haxe.oracle.OracleBaselineCache;
import anyparse.check.haxe.oracle.OracleCoverage;
import anyparse.check.haxe.oracle.OracleRunMemo;
import anyparse.core.FileLines;
import anyparse.query.ReachLiveness.ReachConfiguration;
import haxe.io.Path;

using Lambda;

/** A fixture directory and its one configuration. */
private typedef Fixture = { final dir: String; final oracle: OracleConfig; }

/**
 * `TypedFactsCache` - a run whose facts compile carries the builds' probe answers an input an earlier run compiled from what
 * that run stored, in this checkout or another of the same content, a `--fix` run only for the tree it began on. Compiles are
 * counted by the compiler itself (`CompileCounter`); each fixture names its hxml uniquely, since the store is named by the
 * hxml's file name, and removes it when done.
 */
@:nullSafety(Strict) final class TypedFactsCacheTest extends Test {

	private static final MAIN: String = 'class Main {\n\tstatic function main() {\n\t\tfinal xs = [1, 2];\n\t\ttrace(xs.length);\n\t}\n}\n';

	private static final EDITED: String =
		'class Main {\n\tstatic function main() {\n\t\tfinal xs = [1, 2, 3];\n\t\ttrace(xs.length);\n\t}\n}\n';

	/** A second report over the same input compiles nothing: its facts, its `-v` typecheck and its build come from the store. */
	@:pin('control')
	@:killer('M-FACTSCACHE-NEVER-LOADS')
	@:killer('M-FACTSCACHE-RIDDEN-UNFILED')
	public function testAReportOverAnInputAlreadyCompiledCompilesNothing(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final first: Null<CompilerFacts> = TypedFactsProbe.probeAll(configured(fixture, true));
		Assert.equals(1, CompileCounter.count(fixture.dir), 'the first report compiled');
		Assert.equals(1, kept(fixture, 'json').length, 'and stored what it compiled');
		final again: Array<OracleConfig> = configured(fixture, true);
		final read: Null<CompilerFacts> = TypedFactsProbe.probeAll(again);
		Assert.equals(1, CompileCounter.count(fixture.dir), 'the second report compiled nothing');
		Assert.same(first?.configurations, read?.configurations);
		Assert.equals(0, read?.dropped.length);
		final builds: Array<Null<ReachConfiguration>> = OracleRunMemo.of(again)?.builds(again) ?? [];
		Assert.notNull(builds[0], 'the stored build answers the run, so its probe compiles nothing either');
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An edited source is another input: the report compiles it again. */
	@:pin('control')
	@:killer('M-FACTSCACHE-KEY-BLIND')
	public function testAnEditedInputCompilesAgain(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
		sys.io.File.saveContent('${fixture.dir}/Main.hx', EDITED);
		Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
		Assert.equals(2, CompileCounter.count(fixture.dir), 'the edit missed the stored facts');
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The processes one `--fix` of a project is split into compile the facts of the tree they begin on once between them. */
	@:pin('control')
	@:killer('M-FACTSCACHE-REPORT-ONLY')
	public function testASecondFixRunReadsTheFactsOfTheTreeItBeganOn(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final first: Null<CompilerFacts> = TypedFactsProbe.probeAll(configured(fixture, false));
		final again: Array<OracleConfig> = configured(fixture, false);
		final read: Null<CompilerFacts> = TypedFactsProbe.probeAll(again);
		Assert.same(first?.configurations, read?.configurations);
		Assert.isTrue(CompilerOracle.judging(again).verdict.match(Confirmed), 'the stored typecheck answers the baseline');
		Assert.equals(1, CompileCounter.count(fixture.dir), 'the second run compiled nothing');
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Once a `--fix` run has written, it compiles the facts it asks for, though an earlier run stored those of the very tree it wrote. */
	@:pin('control')
	@:killer('M-FACTSCACHE-FIX-READS')
	public function testAFixRunThatHasWrittenCompilesItsFacts(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final main: String = '${fixture.dir}/Main.hx';
		sys.io.File.saveContent(main, EDITED);
		Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, false)));
		sys.io.File.saveContent(main, MAIN);
		final oracles: Array<OracleConfig> = configured(fixture, false);
		sys.io.File.saveContent(main, EDITED);
		Assert.notNull(TypedFactsProbe.probeAll(oracles));
		Assert.equals(2, CompileCounter.count(fixture.dir));
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A compile is stored only when its input kept its key across the compile and every file it parsed is one the key hashed;
	 * a record is read only under its own key.
	 */
	@:pin('control')
	@:killer('M-FACTSCACHE-STORES-MOVED')
	@:killer('M-FACTSCACHE-STORES-UNHASHED')
	public function testOnlyAnUnmovedFullyHashedCompileIsStoredAndReadUnderItsKey(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final file: String = '${fixture.dir}/Main.hx';
		final ridden: TypedFactsRidden = riddenOf(file, '');
		function key(sources: String, hashed: Map<String, String>): TypedFactsKey {
			return { slot: { bound: 'own', sources: sources, data: null }, base: fixture.dir, hashed: hashed };
		}
		final hashed: TypedFactsKey = key('a', [file => 'h']);
		final facts: String = '${fixture.dir}/facts.jsonl';
		sys.io.File.saveContent(facts, 'facts\n');
		TypedFactsCache.store(fixture.oracle, hashed, key('b', [file => 'h']), facts, ridden);
		Assert.equals(0, kept(fixture, 'json').length, 'the input moved during the compile');
		TypedFactsCache.store(fixture.oracle, key('a', []), key('a', []), facts, ridden);
		Assert.equals(0, kept(fixture, 'json').length, 'the compile parsed a file the key did not hash');
		TypedFactsCache.store(fixture.oracle, hashed, hashed, facts, ridden);
		final stored: Null<TypedFactsStored> = TypedFactsCache.load(fixture.oracle, hashed);
		Assert.notNull(stored);
		final lines: Null<FileLines> = stored == null ? null : TypedFactsCache.dump(stored);
		Assert.same(['facts'], lines == null ? null : [ for (line in lines) line ]);
		lines?.close();
		Assert.isNull(TypedFactsCache.load(fixture.oracle, key('c', [file => 'h'])));
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A dump another run replaced after this run read its record is a miss: that configuration compiles, it is never dropped. */
	@:pin('control')
	@:killer('M-FACTSCACHE-REPLACED-DROPS')
	public function testAReplacedDumpCompilesInsteadOfDropping(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final first: Null<CompilerFacts> = TypedFactsProbe.probeAll(configured(fixture, true));
		for (dump in kept(fixture, 'jsonl')) sys.io.File.saveContent(dump, 'the facts of another tree\n');
		final read: Null<CompilerFacts> = TypedFactsProbe.probeAll(configured(fixture, true));
		Assert.equals(2, CompileCounter.count(fixture.dir), 'the replaced dump compiled again');
		Assert.equals(0, read?.dropped.length);
		Assert.same(first?.configurations, read?.configurations);
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The typecheck stored beside the facts answers a `--fix` run's baseline but not what its build reads: that takes a compile. */
	@:pin('control')
	@:killer('M-RUNMEMO-COVERAGE-RECALLED')
	public function testStoredFactsDoNotSayWhatAFixRunsBuildReads(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, false)));
		sys.FileSystem.deleteFile(OracleBaselineCache.recordFile(fixture.oracle));
		final again: Array<OracleConfig> = configured(fixture, false);
		Assert.notNull(TypedFactsProbe.probeAll(again));
		Assert.isTrue(CompilerOracle.judging(again).verdict.match(Confirmed));
		Assert.equals(1, CompileCounter.count(fixture.dir), 'the store answered the facts and the baseline');
		Assert.isTrue(OracleCoverage.probeAll(again)[0].covers('${fixture.dir}/Main.hx'));
		Assert.equals(2, CompileCounter.count(fixture.dir), 'the coverage compiled');
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** `APQ_NO_ORACLE_CACHE` makes a report compile its facts, stored or not. */
	@:pin('control')
	@:killer('M-RUNMEMO-REPORT-IGNORES-THE-SWITCH')
	public function testTheCacheSwitchMakesAReportCompileItsFacts(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
		CliFixture.withEnv('APQ_NO_ORACLE_CACHE', '1', () -> Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true))));
		Assert.equals(2, CompileCounter.count(fixture.dir));
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A second checkout of the same content reads the facts, the typecheck and the build the first one compiled, each path in
	 * them its own; an edit in it compiles.
	 */
	@:pin('control')
	@:killer('M-FACTSCACHE-CHECKOUT-IN-KEY')
	@:killer('M-FACTSCACHE-FOREIGN-PATHS')
	public function testAnotherCheckoutOfTheSameContentCompilesNothing(): Void {
		#if (sys || nodejs)
		final first: Fixture = repository([]);
		final second: Fixture = copyOf(first);
		Assert.notNull(TypedFactsProbe.probeAll(configured(first, true)));
		Assert.equals(1, CompileCounter.count(first.dir));
		final asked: Array<OracleConfig> = configured(second, true);
		final read: Null<CompilerFacts> = TypedFactsProbe.probeAll(asked);
		Assert.equals(0, CompileCounter.count(second.dir), 'the second checkout compiled nothing');
		Assert.equals(0, read?.dropped.length);
		final build: Null<ReachConfiguration> = OracleRunMemo.of(asked)?.builds(asked)[0];
		final compiled: Array<String> = build?.compiled ?? [];
		Assert.isTrue(compiled.exists(path -> path.endsWith('${Path.withoutDirectory(second.dir)}/Main.hx')), 'the build names its files');
		Assert.isFalse(compiled.exists(path -> path.contains(Path.withoutDirectory(first.dir))), 'and none of the first checkout');
		sys.io.File.saveContent('${second.dir}/Main.hx', EDITED);
		Assert.notNull(TypedFactsProbe.probeAll(configured(second, true)));
		Assert.equals(1, CompileCounter.count(second.dir), 'an edit in it compiles');
		remove(first);
		remove(second);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Facts homed in a library the project keeps under its own root name the checkout by its absolute path: they answer that
	 * checkout again, and another one compiles its own.
	 */
	@:pin('control')
	@:killer('M-FACTSCACHE-NAMED-CHECKOUT-SHARED')
	public function testFactsThatNameTheirCheckoutAnswerItAlone(): Void {
		#if (sys || nodejs)
		final first: Fixture = repository([
			{ name: '.haxelib/shelf/.current', source: '1.0.0' },
			{ name: '.haxelib/shelf/1,0,0/Shelf.hx', source: 'class Shelf {\n\tpublic static function size():Int return 1;\n}\n' },
			{
				name: '.haxelib/shelf/1,0,0/haxelib.json',
				source: '{"name":"shelf","version":"1.0.0","license":"MIT","releasenote":"-","contributors":["a"]}'
			}
		], '-lib shelf\nShelf\n');
		final second: Fixture = copyOf(first);
		Assert.notNull(TypedFactsProbe.probeAll(configured(first, true)));
		Assert.notNull(TypedFactsProbe.probeAll(configured(first, true)));
		Assert.equals(1, CompileCounter.count(first.dir), 'its own checkout reads them again');
		Assert.notNull(TypedFactsProbe.probeAll(configured(second, true)));
		Assert.equals(1, CompileCounter.count(second.dir), 'the other one compiled');
		remove(first);
		remove(second);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Facts no other checkout may read, since the files beside the sources moved during the compile, could not be compared, or a
	 * text spells the mark that stands for a root, are read back by their own checkout word for word.
	 */
	public function testUnsharedFactsAreReadBackWordForWord(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final file: String = '${fixture.dir}/Main.hx';
		final facts: String = '${fixture.dir}/facts.jsonl';
		sys.io.File.saveContent(facts, 'facts\n');
		function key(bound: String, data: Null<String>): TypedFactsKey {
			return { slot: { bound: bound, sources: 'sources', data: data }, base: fixture.dir, hashed: [file => 'h'] };
		}
		final compiles: Array<{ before: Null<String>, after: Null<String>, err: String }> = [
			{ before: 'then', after: 'now', err: '' },
			{ before: null, after: null, err: '' },
			{ before: 'marked', after: 'marked', err: '<<apq:checkout>>/Main.hx' }
		];
		for (taken in compiles) {
			final ridden: TypedFactsRidden = riddenOf(file, taken.err);
			TypedFactsCache.store(fixture.oracle, key('own', taken.before), key('own', taken.after), facts, ridden);
			Assert.same(ridden, TypedFactsCache.load(fixture.oracle, key('own', null))?.ridden);
			for (data in [taken.before, taken.after])
				Assert.isNull(TypedFactsCache.load(fixture.oracle, key('other', data)), 'another checkout compiles');
		}
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A configuration keeps the facts of a few inputs and no more: a dump is large, and every edit is another input. */
	public function testAConfigurationKeepsTheFactsOfAFewInputs(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = project();
		final file: String = '${fixture.dir}/Main.hx';
		final facts: String = '${fixture.dir}/facts.jsonl';
		sys.io.File.saveContent(facts, 'facts\n');
		for (n in 0...8) {
			final key: TypedFactsKey = {
				slot: { bound: 'checkout$n', sources: 'sources', data: null },
				base: fixture.dir,
				hashed: [file => 'h']
			};
			TypedFactsCache.store(fixture.oracle, key, key, facts, riddenOf(file, ''));
			Assert.notNull(TypedFactsCache.load(fixture.oracle, key));
		}
		Assert.equals(4, kept(fixture, 'jsonl').length);
		Assert.equals(4, kept(fixture, 'json').length);
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A checkout whose files beside the sources cannot be compared, one with a repository nested in it, asks for its own facts alone. */
	public function testACheckoutThatCannotBeComparedSharesNoFacts(): Void {
		#if (sys || nodejs)
		final fixture: Fixture = repository([]);
		function compared(): Null<String> {
			return TypedFactsCache.keys(configured(fixture, true), 'engine')[0]?.slot.data;
		}
		Assert.notNull(compared());
		sys.FileSystem.createDirectory('${fixture.dir}/nested');
		sys.io.File.saveContent('${fixture.dir}/nested/table.json', '[1]');
		CliFixture.git('${fixture.dir}/nested', ['init', '-q']);
		Assert.notNull(TypedFactsCache.keys(configured(fixture, true), 'engine')[0]);
		Assert.isNull(compared());
		remove(fixture);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A checkout back at an earlier text of its sources compiles them again when a file a macro may read changed meanwhile, whether
	 * other checkouts may read its facts or not: the facts it had last are of another text.
	 */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-FIRST-NOTE-STANDS')
	public function testAReturnToAnEarlierTextCompilesWhenAFileBesideItChanged(): Void {
		#if (sys || nodejs)
		for (shared in [true, false]) for (tables in [['one', 'two'], ['two', 'one']]) {
			final fixture: Fixture = shared ? repository([]) : project();
			final table: String = '${fixture.dir}/table.txt';
			final main: String = '${fixture.dir}/Main.hx';
			sys.io.File.saveContent(table, tables[0]);
			Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
			sys.io.File.saveContent(main, EDITED);
			Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
			Assert.equals(2, CompileCounter.count(fixture.dir));
			sys.io.File.saveContent(main, MAIN);
			sys.io.File.saveContent(table, tables[1]);
			Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
			Assert.equals(3, CompileCounter.count(fixture.dir), 'shared $shared, ${tables[0]} then ${tables[1]}');
			remove(fixture);
		}
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The facts read from another checkout are the last ones of the checkout that read them, as if it had compiled. */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-HIT-NOT-LAST')
	@:killer('M-ORACLE-SLOTS-HIT-KEEPS-THE-BASELINE')
	public function testFactsReadFromAnotherCheckoutAreTheLastOnes(): Void {
		#if (sys || nodejs)
		final first: Fixture = repository([{ name: 'table.txt', source: 'one' }]);
		final second: Fixture = copyOf(first);
		Assert.notNull(TypedFactsProbe.probeAll(configured(first, true)));
		for (fixture in [second, first]) {
			sys.io.File.saveContent('${fixture.dir}/Main.hx', EDITED);
			Assert.notNull(TypedFactsProbe.probeAll(configured(fixture, true)));
			Assert.equals(1, CompileCounter.count(fixture.dir));
		}
		Assert.isFalse(sys.FileSystem.exists(OracleBaselineCache.recordFile(first.oracle)), 'its baseline is of the text before');
		sys.io.File.saveContent('${first.dir}/Main.hx', MAIN);
		sys.io.File.saveContent('${first.dir}/table.txt', 'two');
		Assert.notNull(TypedFactsProbe.probeAll(configured(first, true)));
		Assert.equals(2, CompileCounter.count(first.dir), 'its own facts of this text are no longer the last');
		remove(first);
		remove(second);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The files of `extension` the store holds for the fixture. */
	private static function kept(fixture: Fixture, extension: String): Array<String> {
		final facts: String = TypedFactsCache.directory(fixture.oracle);
		return sys.FileSystem.exists(facts)
			? [ for (name in sys.FileSystem.readDirectory(facts)) if (Path.extension(name) == extension) '$facts/$name' ]
			: [];
	}

	/** What a compile that parsed `file` alone and printed `err` answered besides its facts. */
	private static function riddenOf(file: String, err: String): TypedFactsRidden {
		return {
			verbose: {
				status: 0,
				out: 'Parsed $file\n',
				err: err,
				failure: '',
				overflowed: false
			},
			configuration: {
				name: 'build',
				defined: [],
				everDefined: [],
				values: [],
				compiled: [file],
				types: []
			}
		};
	}

	#if (sys || nodejs)
	/** A build of `MAIN` that counts its compiles, under an hxml named for this fixture alone. */
	private static function project(): Fixture {
		return fixtureOf('facts-cache-${Std.random(0x7fffffff)}.hxml', [], '');
	}

	/** `project` with the files `more` and the hxml lines `lines`, in a git tree that ignores the count of its compiles. */
	private static function repository(more: Array<{ name: String, source: String }>, lines: String = ''): Fixture {
		final fixture: Fixture = fixtureOf(
			'facts-cache-${Std.random(0x7fffffff)}.hxml', more.concat([{ name: '.gitignore', source: 'compiles.log\n' }]), lines
		);
		CliFixture.git(fixture.dir, ['init', '-q']);
		CliFixture.git(fixture.dir, ['add', '-A']);
		return fixture;
	}

	/** A second checkout of the content `fixture`'s git tree tracks. */
	private static function copyOf(fixture: Fixture): Fixture {
		final dir: String = CliFixture.writeTree('typed_facts_cache', []);
		CliFixture.git(fixture.dir, ['checkout-index', '-a', '--prefix=$dir/']);
		CliFixture.git(dir, ['init', '-q']);
		CliFixture.git(dir, ['add', '-A']);
		return { dir: dir, oracle: { hxml: fixture.oracle.hxml, dir: dir, defines: [] } };
	}

	/**
	 * The build `hxml` of `MAIN` and the files `more`. Its output is named so that the count of its compiles, `compiles.log`, extends the
	 * name: a file git ignores there is left out of what two checkouts are compared by.
	 */
	private static function fixtureOf(hxml: String, more: Array<{ name: String, source: String }>, lines: String): Fixture {
		final dir: String = CliFixture.writeTree('typed_facts_cache', [
			{ name: 'Main.hx', source: MAIN },
			{ name: 'Counter.hx', source: CompileCounter.SOURCE },
			{ name: hxml, source: '-cp .\n-main Main\n--js compiles\n$lines${CompileCounter.MACRO}' }
		].concat(more));
		return { dir: dir, oracle: { hxml: hxml, dir: dir, defines: [] } };
	}

	/** The fixture's configuration as a run carries it: a report (`persisted`) or a `--fix` run, its compiles riding the builds' probe. */
	private static function configured(fixture: Fixture, persisted: Bool): Array<OracleConfig> {
		return OracleRunMemo.attach(
			[fixture.oracle], new OracleRunMemo(persisted, () -> ['${fixture.dir}/Main.hx'], new HaxeQueryPlugin())
		);
	}

	/** Delete the fixture and the records its runs stored. */
	private static function remove(fixture: Fixture): Void {
		final baseline: String = OracleBaselineCache.recordFile(fixture.oracle);
		if (sys.FileSystem.exists(baseline)) sys.FileSystem.deleteFile(baseline);
		final facts: String = TypedFactsCache.directory(fixture.oracle);
		if (sys.FileSystem.exists(facts)) CliFixture.removeDir(facts);
		CliFixture.removeDir(fixture.dir);
	}
	#end

}
