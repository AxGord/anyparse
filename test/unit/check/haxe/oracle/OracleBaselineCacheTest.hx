package unit.check.haxe.oracle;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.haxe.oracle.OracleBaselineCache;
import anyparse.check.haxe.oracle.OracleCache;
import anyparse.check.haxe.oracle.OracleCoverage;
import anyparse.check.haxe.oracle.OracleRunMemo;
import anyparse.proc.ProcessRun;
import anyparse.query.Cli;

/**
 * `OracleBaselineCache` — a `--fix` process answers the baseline of the tree it starts from with the green compile an earlier
 * process made of that very input, and nothing it wrote is ever judged that way. Each `remembering` memo stands for one
 * process; compiles are counted by the compiler itself (`CompileCounter`).
 */
@:nullSafety(Strict) final class OracleBaselineCacheTest extends Test {

	#if (sys || nodejs)
	private static final GOOD: String = 'class Main {\n\tstatic function main() {\n\t\ttrace(1);\n\t}\n}\n';
	private static final EDITED: String = 'class Main {\n\tstatic function main() {\n\t\ttrace(2);\n\t}\n}\n';
	private static final BUILD: String = '-cp .\n-main Main\n--js out.js\n${CompileCounter.MACRO}';

	/** A build that reads `B` only while `flag.txt` stands, which no content fingerprint sees: the list of what it read goes stale. */
	private static final PICKING: Array<{ name: String, source: String }> = [
		{
			name: 'Pick.hx',
			source: 'class Pick {\n\tpublic static macro function go() {\n'
				+ '\t\treturn sys.FileSystem.exists(\'flag.txt\') ? macro B.go() : macro null;\n\t}\n}\n'
		},
		{ name: 'flag.txt', source: '' },
		{ name: 'B.hx', source: 'typedef Rec = {a:Int, b:String}\n\n${putting('B', 'public static function go()', 'Rec')}' },
		{ name: 'Main.hx', source: 'typedef Rec0 = {a:Int, b:String}\n\n${putting('Main', 'static function main()', 'Rec0')}' }
	];
	#end

	/** The second process compiles no baseline, and a report over the same tree not even what the build reads. */
	@:pin('control')
	@:killer('M-BASELINECACHE-NEVER-LOADS')
	public function testASecondFixRunOverTheSameTreeCompilesNoBaseline(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		Assert.isTrue(CompilerOracle.judging(remembering(dir)).verdict.match(Confirmed), 'the first run confirms');
		Assert.equals(1, CompileCounter.count(dir), 'and compiled its baseline');
		final second: Array<OracleConfig> = remembering(dir);
		Assert.isTrue(CompilerOracle.judging(second).verdict.match(Confirmed), 'the second run confirms');
		Assert.isTrue(OracleCoverage.probeAll(reporting(dir))[0].covers('$dir/Main.hx'), 'a report knows what the compile read');
		Assert.equals(1, CompileCounter.count(dir), 'with no compile of its own');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * What a build reads admits an edit, so a `--fix` run compiles it itself, once, though a stored compile answers its baseline:
	 * the stored list still names `B`, which the build stopped reading with no fingerprint changing. The next report reads the
	 * new list.
	 */
	@:pin('control')
	@:killer('M-RUNMEMO-COVERAGE-RECALLED')
	public function testWhatABuildReadsIsCompiledByTheFixRunItself(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch(PICKING);
		if (dir == null) return;
		confirms(remembering(dir));
		Assert.isTrue(OracleCoverage.probeAll(reporting(dir))[0].covers('$dir/B.hx'), 'the build reads B');
		sys.FileSystem.deleteFile('$dir/flag.txt');
		final oracles: Array<OracleConfig> = remembering(dir);
		confirms(oracles);
		Assert.equals(1, CompileCounter.count(dir), 'the stored compile answers the baseline');
		Assert.isFalse(OracleCoverage.probeAll(oracles)[0].covers('$dir/B.hx'), 'but not what the build reads');
		Assert.isFalse(OracleCoverage.probeAll(oracles)[0].covers('$dir/B.hx'), 'nor when asked again');
		Assert.equals(2, CompileCounter.count(dir), 'which one compile of the run answers');
		Assert.isFalse(OracleCoverage.probeAll(reporting(dir))[0].covers('$dir/B.hx'), 'and leaves for the next run');
		Assert.equals(2, CompileCounter.count(dir));
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An edit of a file only a stale stored list names is declined: no compile of this run would see it. */
	@:pin('control')
	@:killer('M-RUNMEMO-COVERAGE-RECALLED')
	public function testAnEditInAFileOnlyAStaleListNamesIsDeclined(): Void {
		#if nodejs
		final dir: Null<String> = scratch(PICKING.concat([{ name: 'apq.json', source: '{"compilerOracle":[{"hxml":"build.hxml"}]}' }]));
		if (dir == null) return;
		final before: String = File.getContent('$dir/B.hx');
		final fix: (String) -> String = file ->
			CliFixture.captureStderr(Cli.run.bind(['lint', '--fix', '--rule', 'prefer-final-typedef-fields', '$dir/$file']));
		fix('Main.hx');
		sys.FileSystem.deleteFile('$dir/flag.txt');
		final said: String = fix('B.hx');
		Assert.isTrue(said.indexOf('risky-fix DECLINED') >= 0, said);
		Assert.equals(before, File.getContent('$dir/B.hx'));
		remove(dir);
		#else
		Assert.pass('stderr capture needs the node target');
		#end
	}

	/** Another input is another key: the second process compiles the edited tree. */
	@:pin('control')
	@:killer('M-BASELINECACHE-KEY-BLIND')
	public function testAnEditedTreeCompilesItsOwnBaseline(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		confirms(remembering(dir));
		File.saveContent('$dir/Main.hx', EDITED);
		confirms(remembering(dir));
		Assert.equals(2, CompileCounter.count(dir), 'the edit missed the stored baseline');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A tree the run itself wrote is compiled even when an earlier process stored a green compile of exactly that tree. */
	@:pin('control')
	@:killer('M-BASELINECACHE-ANSWERS-A-WRITE')
	public function testATreeTheRunWroteIsAlwaysCompiled(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		File.saveContent('$dir/Main.hx', EDITED);
		confirms(remembering(dir));
		Assert.isTrue(sys.FileSystem.exists(OracleBaselineCache.recordFile(oracleOf(dir))), 'the edited tree is stored');
		File.saveContent('$dir/Main.hx', GOOD);
		final oracles: Array<OracleConfig> = remembering(dir);
		File.saveContent('$dir/Main.hx', EDITED);
		Assert.isTrue(CompilerOracle.typecheckAll(oracles, true).match(Confirmed), 'the write confirms');
		Assert.equals(2, CompileCounter.count(dir), 'by a compile of its own');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The green compile of the tree a run leaves behind answers the baseline of the process that starts from it. */
	@:pin('control')
	@:killer('M-BASELINECACHE-WRITTEN-TREE-UNSTORED')
	public function testTheTreeARunWroteIsTheNextRunsBaseline(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		final first: Array<OracleConfig> = remembering(dir);
		confirms(first);
		File.saveContent('$dir/Main.hx', EDITED);
		Assert.isTrue(CompilerOracle.typecheckAll(first, true).match(Confirmed), 'the write confirms');
		Assert.isTrue(CompilerOracle.judging(remembering(dir)).verdict.match(Confirmed), 'the next run confirms');
		Assert.equals(2, CompileCounter.count(dir), 'and compiled nothing');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A project whose own sources arrive through `-lib`: those directories are hashed once per process, so the compile of an
	 * edited file would be stored under its text before the edit. It is not stored, and the record of that text stands.
	 */
	@:pin('control')
	@:killer('M-BASELINECACHE-STORES-A-STALE-LIBRARY')
	public function testAWriteIntoALibraryIsNotStored(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeTree('baselinelib', [
			{ name: 'src/Main.hx', source: GOOD },
			{ name: 'build.hxml', source: '-lib mylib\n-main Main\n--js out.js\n' },
			{ name: '.haxelib/.repo-version', source: '1\n' },
			{ name: '.haxelib/mylib/.dev', source: '' }
		]);
		File.saveContent('$dir/.haxelib/mylib/.dev', '$dir/src/');
		if (!available(dir)) return;
		final oracles: Array<OracleConfig> = remembering(dir, 'src/Main.hx');
		Assert.isTrue(CompilerOracle.judging(oracles).verdict.match(Confirmed), 'the baseline confirms');
		final record: String = OracleBaselineCache.recordFile(oracleOf(dir));
		Assert.isTrue(sys.FileSystem.exists(record), 'and is stored');
		sys.FileSystem.deleteFile(record);
		File.saveContent('$dir/src/Main.hx', EDITED);
		Assert.isTrue(CompilerOracle.typecheckAll(oracles, true).match(Confirmed), 'the write confirms');
		Assert.isFalse(sys.FileSystem.exists(record), 'and is not stored');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A configuration its generation raced, or one typing modules beside its hxml, leaves no baseline behind. */
	@:pin('control')
	@:killer('M-BASELINECACHE-STORES-A-RACED-BUILD')
	public function testACompileThatIsNotItsHxmlAloneIsNotStored(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		for (oracle in notTheHxmlAlone(dir)) {
			confirms(OracleRunMemo.attach([oracle], new OracleRunMemo(false, () -> ['$dir/Main.hx'])));
			Assert.isFalse(sys.FileSystem.exists(OracleBaselineCache.recordFile(oracle)));
		}
		Assert.equals(2, CompileCounter.count(dir), 'both compiled');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** The stored baseline of an hxml answers neither a configuration its generation raced nor one typing modules beside it. */
	@:pin('control')
	@:killer('M-BASELINECACHE-STORES-A-RACED-BUILD')
	public function testAStoredBaselineAnswersItsHxmlAlone(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		confirms(remembering(dir));
		for (oracle in notTheHxmlAlone(dir)) confirms(OracleRunMemo.attach([oracle], new OracleRunMemo(false, () -> ['$dir/Main.hx'])));
		Assert.equals(3, CompileCounter.count(dir), 'each compiled for itself');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** What the run compiled itself is never replaced by what another process stored of the same input meanwhile. */
	public function testARunsOwnCompileStandsOverAStoredOne(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		final oracles: Array<OracleConfig> = remembering(dir);
		confirms(oracles);
		final scan: Null<OracleScan> = OracleCache.scanned('build.hxml', dir, []);
		Assert.notNull(scan);
		if (scan != null) OracleBaselineCache.store(oracleOf(dir), scan, transcript(0, '$dir/Counter.hx'));
		Assert.isTrue(OracleCoverage.probeAll(oracles)[0].covers('$dir/Main.hx'), 'the run reads its own compile');
		Assert.isFalse(OracleCoverage.probeAll(reporting(dir))[0].covers('$dir/Main.hx'), 'a report reads the stored one');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A compile filed under another input than the one last fingerprinted is not stored: the record would name the wrong tree. */
	public function testACompileOfAnotherInputIsNotStored(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('baselineother', [
			{ name: 'Main.hx', source: GOOD },
			{ name: 'build.hxml', source: '-cp .\n-main Main\n--js out.js\n' }
		]);
		if (!available(dir)) return;
		final oracles: Array<OracleConfig> = remembering(dir);
		final memo: Null<OracleRunMemo> = OracleRunMemo.of(oracles);
		final before: Null<String> = memo?.fingerprints(oracles)[0];
		File.saveContent('$dir/Main.hx', EDITED);
		Assert.notEquals(before, memo?.fingerprints(oracles)[0]);
		memo?.file(oracles[0], true, before, before, transcript(0, '$dir/Main.hx'));
		Assert.isFalse(sys.FileSystem.exists(OracleBaselineCache.recordFile(oracleOf(dir))));
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** `APQ_NO_ORACLE_CACHE` makes a `--fix` run compile its own baseline, as it makes a report compile its own verdict. */
	@:pin('control')
	@:killer('M-BASELINECACHE-IGNORES-THE-SWITCH')
	public function testTheCacheSwitchDeclinesTheStoredBaseline(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		confirms(remembering(dir));
		CliFixture.withEnv('APQ_NO_ORACLE_CACHE', '1', () -> confirms(remembering(dir)));
		Assert.equals(2, CompileCounter.count(dir), 'the declined cache answered nothing');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Only a green compile that read nothing but hashed files is kept: a red one would drop its build from judging. */
	@:pin('control')
	@:killer('M-BASELINECACHE-KEEPS-A-RED')
	@:killer('M-BASELINECACHE-STORES-UNHASHED')
	public function testOnlyAGreenFullyHashedCompileIsStored(): Void {
		#if (sys || nodejs)
		final dir: String = CliFixture.writeDir('baselinerecord', [{ name: 'Main.hx', source: GOOD }]);
		final oracle: OracleConfig = oracleOf(dir);
		final file: String = '$dir/Main.hx';
		final hashed: OracleScan = {
			fingerprint: 'f',
			roots: [dir],
			hashed: [file => 'h'],
			libraries: [],
			outputs: []
		};
		OracleBaselineCache.store(oracle, hashed, transcript(1, file));
		Assert.isNull(OracleBaselineCache.load(oracle, 'f'), 'a red compile is not kept');
		final overflowed: ProcessRun = transcript(0, file);
		overflowed.overflowed = true;
		OracleBaselineCache.store(oracle, hashed, overflowed);
		Assert.isNull(OracleBaselineCache.load(oracle, 'f'), 'nor one whose output was cut off');
		final failed: ProcessRun = transcript(0, file);
		failed.failure = 'it did not run';
		OracleBaselineCache.store(oracle, hashed, failed);
		Assert.isNull(OracleBaselineCache.load(oracle, 'f'), 'nor one that did not run');
		OracleBaselineCache.store(oracle, {
			fingerprint: 'f',
			roots: [dir],
			hashed: [],
			libraries: [],
			outputs: []
		}, transcript(0, file));
		Assert.isNull(OracleBaselineCache.load(oracle, 'f'), 'nor one that read a file the fingerprint did not hash');
		OracleBaselineCache.store(oracle, hashed, transcript(0, file));
		Assert.equals('Parsed $file\n', OracleBaselineCache.load(oracle, 'f')?.out);
		Assert.isNull(OracleBaselineCache.load(oracle, 'g'), 'a record answers its own input only');
		File.saveContent(OracleBaselineCache.recordFile(oracle), '{"format":');
		Assert.isNull(OracleBaselineCache.load(oracle, 'f'), 'a damaged record is a miss');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A `-v` compile of the configuration that rejects drops the stored baseline, even one whose input could not be named or moved, or
	 * whose errors outgrew the buffer, which leaves it no status.
	 */
	@:pin('control')
	@:killer('M-RUNMEMO-RED-KEEPS-THE-BASELINE')
	@:killer('M-RUNMEMO-RED-OF-A-MOVED-INPUT-DROPS-NOTHING')
	public function testARejectionDropsTheStoredBaseline(): Void {
		#if (sys || nodejs)
		final inputs: Array<Array<Null<String>>> = [['f', 'f'], ['f', 'g'], [null, null]];
		for (input in inputs) {
			final kept: Bool = keepsBaseline(oracleOf, true, input[0], input[1], transcript(1, 'Main.hx'));
			Assert.isFalse(kept, 'the input ${input[0]}, then ${input[1]}');
		}
		final cut: ProcessRun = {
			status: null,
			out: '',
			err: 'Main.hx:1: ',
			failure: 'the output outgrew the buffer',
			overflowed: true
		};
		Assert.isFalse(keepsBaseline(oracleOf, true, 'f', 'f', cut), 'one whose errors were cut off');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A verdict recorded with no run to remember its compile drops the baseline when it rejects, and leaves it when it confirms. */
	@:pin('control')
	@:killer('M-ORACLE-REJECTED-VERDICT-DROPS-NOTHING')
	public function testARecordedRejectionAloneDropsTheStoredBaseline(): Void {
		#if (sys || nodejs)
		final dir: Null<String> = scratch();
		if (dir == null) return;
		confirms(remembering(dir));
		final record: String = OracleBaselineCache.recordFile(oracleOf(dir));
		final input: String = OracleCache.fingerprint('build.hxml', dir) ?? '';
		Assert.isTrue(OracleCache.storeIfUnchanged('build.hxml', dir, input, Confirmed, null, null, ['$dir/Main.hx']));
		Assert.isTrue(sys.FileSystem.exists(record));
		Assert.isFalse(OracleCache.storeIfUnchanged('build.hxml', dir, input, Rejected('refused'), null, null, null));
		Assert.isFalse(sys.FileSystem.exists(record), 'though the verdict itself could not be stored');
		remove(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * What says nothing of the state the checkout is in leaves the baseline: the plain compile of a candidate edit, one cancelled or
	 * that never ran, and a compile that is not the hxml's alone.
	 */
	@:pin('control')
	@:killer('M-RUNMEMO-PLAIN-RED-DROPS-THE-BASELINE')
	@:killer('M-RUNMEMO-CANCELLED-RED-DROPS-THE-BASELINE')
	@:killer('M-RUNMEMO-MODULE-RED-DROPS-THE-BASELINE')
	public function testAnotherRejectionLeavesTheStoredBaseline(): Void {
		#if (sys || nodejs)
		final red: ProcessRun = transcript(1, 'Main.hx');
		final cancelled: ProcessRun = transcript(1, 'Main.hx');
		cancelled.cancelled = true;
		final unrun: ProcessRun = transcript(1, 'Main.hx');
		unrun.failure = 'it did not run';
		Assert.isTrue(keepsBaseline(oracleOf, false, 'f', 'f', red), 'a plain compile');
		Assert.isTrue(keepsBaseline(oracleOf, true, 'f', 'f', cancelled), 'a cancelled one');
		Assert.isTrue(keepsBaseline(oracleOf, true, 'f', 'f', unrun), 'one that did not run');
		for (i in 0...2) Assert.isTrue(keepsBaseline(dir -> notTheHxmlAlone(dir)[i], true, 'f', 'f', red), 'one of more than the hxml');
		#else
		Assert.pass('non-sys target');
		#end
	}

	#if (sys || nodejs)
	/**
	 * Whether the baseline stored for a project still stands once `run`, a `-v` (`verbose`) or plain compile of the configuration `of`
	 * names there, is filed with its input hashed to `before` and then `after`.
	 */
	private static function keepsBaseline(
		of: (dir: String) -> OracleConfig, verbose: Bool, before: Null<String>, after: Null<String>, run: ProcessRun
	): Bool {
		final dir: String = CliFixture.writeDir('baselinered', []);
		final stored: OracleConfig = oracleOf(dir);
		OracleBaselineCache.store(stored, {
			fingerprint: 'f',
			roots: [dir],
			hashed: ['$dir/Main.hx' => 'h'],
			libraries: [],
			outputs: []
		}, transcript(0, '$dir/Main.hx'));
		Assert.notNull(OracleBaselineCache.load(stored, 'f'), 'the baseline is stored');
		new OracleRunMemo(false, () -> []).file(of(dir), verbose, before, after, run);
		final kept: Bool = OracleBaselineCache.load(stored, 'f') != null;
		remove(dir);
		return kept;
	}

	/** The configurations of the project in `dir` whose compile is not `build.hxml`'s alone: a raced one and one naming a module. */
	private static function notTheHxmlAlone(dir: String): Array<OracleConfig> {
		return [
			{
				hxml: 'build.hxml',
				dir: dir,
				defines: [],
				raced: 'an input moved'
			},
			{
				hxml: 'build.hxml',
				dir: dir,
				defines: [],
				modules: ['Main']
			}
		];
	}

	/** What a `-v` compile that ended with `status` and parsed `file` printed. */
	private static function transcript(status: Int, file: String): ProcessRun {
		return {
			status: status,
			out: 'Parsed $file\n',
			err: '',
			failure: '',
			overflowed: false
		};
	}

	/**
	 * The class `name` whose `method` puts a literal of the typedef `record`
	 * into a map, which compiles only while its fields are writable.
	 */
	private static function putting(name: String, method: String, record: String): String {
		final pick: String = name == 'Main' ? '\t\tPick.go();\n' : '';
		return 'class $name {\n\t$method {\n\t\tfinal m:Map<String, $record> = [];\n\t\tm[\'x\'] = {a: 1, b: \'y\'};\n\t\ttrace(m);\n$pick'
			+ '\t}\n}\n';
	}

	/**
	 * A scratch project of `sources`, `GOOD` by default, counting its
	 * compiles, or null (the test passed) when no compiler is available.
	 */
	private static function scratch(?sources: Array<{ name: String, source: String }>): Null<String> {
		final dir: String = CliFixture.writeDir('baselinecache', [
			{ name: 'Counter.hx', source: CompileCounter.SOURCE },
			{ name: 'build.hxml', source: BUILD }
		].concat(sources ?? [{ name: 'Main.hx', source: GOOD }]));
		if (!available(dir)) return null;
		sys.FileSystem.deleteFile('$dir/compiles.log');
		return dir;
	}

	/** Whether the project in `dir` typechecks; one that does not is removed and the test passes, no compiler being there to ask. */
	private static function available(dir: String): Bool {
		if (CompilerOracle.typecheck('build.hxml', dir).match(Confirmed)) return true;
		CliFixture.removeDir(dir);
		Assert.pass('haxe unavailable — skipped');
		return false;
	}

	/** Take the baseline of `oracles`, which confirms. */
	private static function confirms(oracles: Array<OracleConfig>): Void {
		Assert.isTrue(CompilerOracle.judging(oracles).verdict.match(Confirmed), 'the baseline confirms');
	}

	private static function oracleOf(dir: String): OracleConfig {
		return { hxml: 'build.hxml', dir: dir, defines: [] };
	}

	/** The one configuration of `dir` as a `--fix` process that may write `main` prepares it: carrying a fresh memo. */
	private static function remembering(dir: String, main: String = 'Main.hx'): Array<OracleConfig> {
		return OracleRunMemo.attach([oracleOf(dir)], new OracleRunMemo(false, () -> ['$dir/$main']));
	}

	/** The one configuration of `dir` as a report carries it: a fresh memo that reads the stores for every answer. */
	private static function reporting(dir: String): Array<OracleConfig> {
		return OracleRunMemo.attach([oracleOf(dir)], new OracleRunMemo(true, () -> []));
	}

	/** Delete the project in `dir` and the baseline its runs stored. */
	private static function remove(dir: String): Void {
		final record: String = OracleBaselineCache.recordFile(oracleOf(dir));
		if (sys.FileSystem.exists(record)) sys.FileSystem.deleteFile(record);
		CliFixture.removeDir(dir);
	}
	#end

}
