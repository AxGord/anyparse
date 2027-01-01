package unit.check.haxe.oracle;

#if (sys || nodejs)
import sys.io.File;
#end
import anyparse.check.FixVerifier;
import anyparse.check.haxe.oracle.OracleCache;
import anyparse.core.ContentHash;
import anyparse.core.EnvFlag;
import anyparse.query.Cli;
import anyparse.query.OracleProvider.OracleOutcome;

/**
 * End-to-end and unit coverage of the content-addressed oracle verdict cache
 * (`OracleCache`): the HIT that skips a whole project typecheck, the MISS that a
 * same-second content edit still forces, the fall-through on every corrupt or
 * mismatched record, and the discriminating pair proving `--fix` never reads it.
 *
 * Every filesystem/compiler scenario is wrapped in `#if (sys || nodejs)` and probes
 * `haxe` availability first (`oracleWorks`), skipping with `Assert.pass` on a host
 * without a compiler. The token- and probe-parsing tests are pure and always run.
 *
 * Fixtures are `CliFixture.writeDir` temp dirs holding `Good.hx`, a `-cp .` hxml and an
 * `apq.json` naming it. Each `writeDir` call yields a UNIQUE directory, which is
 * what keeps every test's fingerprint — and therefore its cache file — distinct.
 */
@:nullSafety(Strict) final class OracleCacheTest extends Test {

	/**
	 * Every token shape `hxmlRefs` must read: a comment line, all three classpath spellings,
	 * both library spellings, an include, flags it must ignore, and two tokens on one line.
	 */
	private static final HXML_FIXTURE: String = '# a comment\n-cp src\n--class-path test\n-lib utest\n'
		+ '--library hxnodejs:1.2.3\nother.hxml\n-D analyzer-optimize\n-js bin/out.js\n-cp lib -lib heaps\n';

	/** A `haxe -v` stdout shaped exactly as the real compiler prints it, empty classpath entry included. */
	private static final PROBE_STDOUT: String =
		'Classpath: /a/;;/b/std/\nDefines: dce=std;haxe=4.3.7;utest=1.13.2\nParsed /b/std/StdTypes.hx\n';

	#if (sys || nodejs)
	private static final VALID: String = 'class Good {\n\tstatic function main() {\n\t\tvar x:Int = 1;\n\t\ttrace(x);\n\t}\n}\n';
	private static final BROKEN: String = 'class Good {\n\tstatic function main() {\n\t\tvar x:Int = "no";\n\t\ttrace(x);\n\t}\n}\n';
	private static final OTHER: String = 'class Good {\n\tstatic function main() {\n\t\tvar y:Int = 7;\n\t\ttrace(y);\n\t}\n}\n';
	private static final HXML: String = '-cp .\n-main Good\n';
	private static final CONFIG: String = '{"compilerOracle":"check.hxml"}';
	#end

	/**
	 * THE HIT. Two identical lints of an untouched tree must spawn the compiler once.
	 * The second run re-derives the same fingerprint, finds the stored verdict and
	 * returns it, so `CompilerOracle.invocations` — a pure spawn counter for
	 * `haxe <hxml> --no-output` — does not move, and the verdict is still a pass.
	 */
	public function testUnchangedTreeIsNotTypecheckedTwice(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		if (cacheDeclined()) return;
		final dir: String = writeLintDir(VALID);
		Assert.equals(0, Cli.run(['lint', '$dir/Good.hx']), 'the cold run confirms and records');
		final before: Int = CompilerOracle.invocations;
		Assert.equals(0, Cli.run(['lint', '$dir/Good.hx']), 'the cached verdict is still a pass');
		Assert.equals(before, CompilerOracle.invocations, 'an unchanged tree is not typechecked twice');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * THE MISS, and the staleness proof. The break is written in the SAME wall-clock
	 * second as the read that preceded it — precisely the case the compiler's
	 * one-second modification-time granularity cannot see, and content hashing can.
	 *
	 * This is the test that would go green on a BROKEN build if the key were ever
	 * mtime-based: the recorded `Confirmed` would still match and the run would report
	 * a project that no longer typechecks as clean.
	 */
	public function testChangedSourceMissesAndReTypechecks(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		if (cacheDeclined()) return;
		final dir: String = writeLintDir(VALID);
		Assert.equals(0, Cli.run(['lint', '$dir/Good.hx']), 'the first run records a Confirmed');
		File.saveContent('$dir/Good.hx', BROKEN);
		final before: Int = CompilerOracle.invocations;
		Assert.equals(1, Cli.run(['lint', '$dir/Good.hx']), 'the broken tree is rejected, not read off the cache');
		Assert.isTrue(CompilerOracle.invocations > before, 'a content change forces a real typecheck');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A tree nothing has ever recorded a verdict for has no record to find: `lookup` is null and the caller runs the compiler. */
	public function testAbsentCacheFallsThrough(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final print: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (print == null)
			Assert.pass('no fingerprint on this host — skipped');
		else
			Assert.isNull(OracleCache.lookup('check.hxml', dir, print), 'nothing recorded means nothing to reuse');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Three ways a record can fail to be believed, and the one way it is: unparseable
	 * bytes, a well-formed record carrying a DIFFERENT fingerprint, and finally a
	 * genuine store under the current one. The first two must be indistinguishable from
	 * an absent cache — silence, never a guess.
	 */
	public function testCorruptCacheFallsThrough(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final print: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (print == null) {
			skipNoFingerprint(dir);
			return;
		}
		final record: String = OracleCache.cacheFile('check.hxml', dir, print);
		File.saveContent(record, 'not json at all');
		Assert.isNull(OracleCache.lookup('check.hxml', dir, print), 'unparseable bytes are not a verdict');
		File.saveContent(record, '{"fingerprint":"deadbeef","verdict":"confirmed","errors":""}');
		Assert.isNull(OracleCache.lookup('check.hxml', dir, print), 'a record for another tree is not a verdict for this one');
		OracleCache.store('check.hxml', dir, print, Confirmed);
		final reused: Null<OracleOutcome> = OracleCache.lookup('check.hxml', dir, print);
		Assert.isTrue(reused != null && reused.match(Confirmed), 'a record stored under this fingerprint IS reused');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Two configurations sharing ONE hxml and differing only in a define do not share a record.
	 *
	 * They are two different compiles with two different verdicts, so a key blind to the defines
	 * answers one configuration's question with the other's stored answer — silent corruption
	 * rather than a missed hit, and the one cache failure this class's content hashing cannot
	 * recover from. Both halves of the key are asserted: the record's PATH and the fingerprint
	 * stored in it.
	 */
	public function testTwoConfigurationsSharingOneHxmlDoNotShareARecord(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final plain: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (plain == null) {
			skipNoFingerprint(dir);
			return;
		}
		final withDefine: Null<String> = OracleCache.fingerprint('check.hxml', dir, ['GRID_MODE']);
		Assert.notEquals(plain, withDefine, 'the fingerprint carries the defines');
		Assert.notEquals(
			OracleCache.cacheFile('check.hxml', dir, plain), OracleCache.cacheFile('check.hxml', dir, withDefine ?? '', ['GRID_MODE']),
			'and so does the record path, so neither configuration overwrites the other'
		);
		// The end-to-end direction: a verdict stored for the bare configuration must not be
		// reused for the one that adds a define, whichever half of the key would have leaked.
		OracleCache.store('check.hxml', dir, plain, Confirmed);
		Assert.isNull(
			withDefine == null ? null : OracleCache.lookup('check.hxml', dir, withDefine, ['GRID_MODE']),
			'the define-carrying configuration finds nothing recorded for itself'
		);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The discriminating pair. Arm A poisons the cache with a `Rejected` on a project
	 * that DOES typecheck and shows report mode reading it — without that arm the test
	 * would be vacuous, since a cache nobody consults passes "fix ignores it" trivially.
	 * Arm B then runs the `--fix` verification over the same poisoned record and gets
	 * the compiler's own answer, because `FixVerifier` calls `CompilerOracle` directly
	 * and never comes near this cache.
	 */
	public function testFixNeverConsultsTheCache(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		if (cacheDeclined()) return;
		final dir: String = writeLintDir(VALID);
		final print: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (print == null) {
			skipNoFingerprint(dir);
			return;
		}
		OracleCache.store('check.hxml', dir, print, Rejected('poisoned'));
		final before: Int = CompilerOracle.invocations;
		Assert.equals(1, Cli.run(['lint', '$dir/Good.hx']), 'report mode reads the poisoned verdict');
		Assert.equals(before, CompilerOracle.invocations, 'and reads it INSTEAD of compiling — the poison is real');

		OracleCache.store('check.hxml', dir, print, Rejected('poisoned'));
		final path: String = '$dir/Good.hx';
		final result: FixVerifyResult = FixVerifier.verify(
			[{ file: path, source: VALID }], [new TestRiskyLiteralRewrite('2')],
			new HaxeQueryPlugin(), [{ hxml: 'check.hxml', dir: dir, defines: [] }], (p, c) -> File.saveContent(p, c)
		);
		Assert.isTrue(result.baseline.match(Confirmed), 'the fix path asked the compiler itself, not the cache');
		Assert.equals(1, result.applied.length, 'and applied the risky fix the poisoned record would have blocked');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The hxml grammar as the compiler reads it (Haxe 4.3.7): comments skipped, all three classpath spellings, both library
	 * spellings with the version suffix stripped, includes by extension — and a line holding a flag is split ONCE, so
	 * `-cp lib -lib heaps` is the one classpath `lib -lib heaps` and binds no library.
	 */
	@:pin('control')
	@:killer('M-HXML-SPLIT-LAST-SPACE')
	public function testHxmlRefsReadsCpLibAndIncludes(): Void {
		final refs: HxmlRefs = OracleCache.hxmlRefs(HXML_FIXTURE);
		Assert.same(['src', 'test', 'lib -lib heaps'], refs.classPaths);
		Assert.same(['utest', 'hxnodejs'], refs.libs);
		Assert.same(['other.hxml'], refs.includes);
		Assert.same(['bin/out.js'], refs.outputs);
	}

	/**
	 * The argument list an hxml hands the compiler, each spelling probed on Haxe 4.3.7: a tab is no separator (`-cp\tsrc`
	 * is one unknown option), a `#` after a value is part of it, quotes enclosing a value or a whole line are dropped,
	 * blanks and a `\r` around a line are trimmed, and a flag's value may stand on the next line.
	 */
	@:pin('control')
	@:killer('M-HXML-SPLIT-LAST-SPACE')
	@:killer('M-HXML-QUOTES-KEPT')
	public function testHxmlArgsReadTheLinesAsTheCompilerDoes(): Void {
		Assert.same(['-cp\tsrc'], OracleCache.hxmlArgs('-cp\tsrc\n'));
		Assert.same(['-cp', 'lib # comment'], OracleCache.hxmlArgs('-cp lib # comment\n'));
		Assert.same(['-cp', 'src', '-cp', 'my dir'], OracleCache.hxmlArgs('-cp "src"\n"-cp my dir"\n'));
		Assert.same(['-cp', 'src', '-main', 'Main'], OracleCache.hxmlArgs('  -cp   src  \r\n# -cp gone\n\n-main Main\r\n'));
		Assert.same(['--class-path', 'lib', '-D', 'a=b'], OracleCache.hxmlArgs('--class-path=lib\n-D a=b\n'));
		Assert.same(['--macro', 'a("b c")', 'x=y z'], OracleCache.hxmlArgs('--macro=a("b c")\nx=y z\n'));
		Assert.same(['lib'], OracleCache.hxmlRefs('-cp\nlib\n').classPaths);
	}

	/**
	 * The `haxe -v` probe parsing: the classpath entries with the empty one dropped,
	 * the whole `Defines:` line, and null/empty degradation when neither line is there.
	 */
	public function testProbeParsingReadsClasspathAndDefines(): Void {
		Assert.same(['/a/', '/b/std/'], OracleCache.probeDirs(PROBE_STDOUT));
		Assert.equals('Defines: dce=std;haxe=4.3.7;utest=1.13.2', OracleCache.probeDefines(PROBE_STDOUT));
		Assert.same([], OracleCache.probeDirs('Parsed /b/std/StdTypes.hx\n'));
		Assert.isNull(OracleCache.probeDefines('Parsed /b/std/StdTypes.hx\n'));
	}

	/**
	 * The key is CONTENT, not "something happened": rewriting a source moves the
	 * fingerprint, and restoring the original bytes moves it back to the very same
	 * value. A key derived from a modification time or a counter could satisfy the
	 * first half and never the second.
	 */
	public function testFingerprintTracksContent(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final path: String = '$dir/Good.hx';
		final first: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (first == null) {
			Assert.pass('no fingerprint on this host — skipped');
			CliFixture.removeDir(dir);
			return;
		}
		File.saveContent(path, OTHER);
		final changed: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		Assert.notEquals(first, changed, 'different content, different key');
		File.saveContent(path, VALID);
		Assert.equals(first, OracleCache.fingerprint('check.hxml', dir), 'the original bytes restore the original key');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A verdict is filed under the fingerprint taken BEFORE its compile only while the input still hashes to it: a tree
	 * that moved during the compile (an editor saving, another run regenerating) produced a verdict about neither state.
	 */
	@:pin('control')
	@:killer('M-ORACLE-CACHE-STORES-A-MOVED-FINGERPRINT')
	public function testAVerdictIsNotFiledUnderAFingerprintTheTreeLeft(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = writeLintDir(VALID);
		final hxml: String = '$dir/check.hxml';
		final before: Null<String> = OracleCache.fingerprint(hxml, dir);
		if (before == null) {
			skipNoFingerprint(dir);
			return;
		}
		final read: Array<String> = ['$dir/Good.hx'];
		File.saveContent('$dir/Good.hx', BROKEN);
		Assert.isFalse(OracleCache.storeIfUnchanged(hxml, dir, before, Confirmed, null, null, read), 'the tree moved: nothing is stored');
		Assert.isNull(OracleCache.lookup(hxml, dir, before), 'so the old tree has no verdict to hand out');
		Assert.isTrue(
			OracleCache.storeIfUnchanged(hxml, dir, OracleCache.fingerprint(hxml, dir) ?? '', Rejected('x'), null, null, read),
			'an unmoved one is'
		);
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A fingerprint taken with a memo reads a source the memo already holds from the memo, not from disk — the one read
	 * per source a run over many configurations pays. Proven by a memo that lies about the source: the key moves.
	 */
	@:pin('control')
	@:killer('M-ORACLE-CACHE-MEMO-UNREAD')
	public function testAFingerprintReadsItsSourcesThroughTheMemo(): Void {
		#if (sys || nodejs)
		if (!oracleWorks()) {
			Assert.pass('haxe unavailable — skipped');
			return;
		}
		final dir: String = writeLintDir(VALID);
		final hxml: String = '$dir/check.hxml';
		final plain: Null<String> = OracleCache.scanned(hxml, dir)?.fingerprint;
		if (plain == null) {
			skipNoFingerprint(dir);
			return;
		}
		final memo: Map<String, String> = [];
		Assert.equals(plain, OracleCache.scanned(hxml, dir, null, memo)?.fingerprint, 'an empty memo changes nothing');
		for (path in memo.keys()) memo[path] = 'not-the-content';
		Assert.notEquals(plain, OracleCache.scanned(hxml, dir, null, memo)?.fingerprint, 'a filled memo is what the key is built from');
		final held: Map<String, String> = [];
		final whole: Null<String> = OracleCache.fingerprint(hxml, dir, null, held);
		File.saveContent('$dir/only.txt', 'moved');
		Assert.equals(whole, OracleCache.fingerprint(hxml, dir, null, held), 'the files beside the sources are read once as well');
		Assert.notEquals(whole, OracleCache.fingerprint(hxml, dir));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Configurations fingerprinted together share one walk of each directory (`OracleRunMemo.fingerprints`) and still
	 * fingerprint exactly as each does alone: a nested `-cp` and one outside the compile root included, in either order.
	 */
	@:pin('control')
	@:killer('M-ORACLE-CACHE-WALK-FIRST-ONLY')
	public function testFingerprintsSharingOneWalkEqualTheirOwn(): Void {
		#if (sys || nodejs)
		final ext: String = CliFixture.writeTree('oraclecacheext', [{ name: 'Ext.hx', source: 'class Ext {}\n' }]);
		final dir: String = CliFixture.writeTree('oraclecachewalk', [
			{ name: 'Good.hx', source: VALID },
			{ name: 'sub/Inner.hx', source: 'class Inner {}\n' },
			{ name: 'a.hxml', source: '-cp .\n-cp $ext\n-main Good\n' },
			{ name: 'b.hxml', source: '-cp .\n-cp sub\n-main Good\n' }
		]);
		final alone: Array<Null<String>> = [ for (h in ['b.hxml', 'a.hxml']) OracleCache.scanned(h, dir)?.fingerprint ];
		if (alone[0] == null) {
			Assert.pass('no fingerprint on this host — skipped');
		} else {
			final contents: Map<String, String> = [];
			final walks: Map<String, Map<String, String>> = [];
			final shared: Array<Null<String>> = [
				for (h in ['b.hxml', 'a.hxml']) OracleCache.scanned(h, dir, [], contents, walks)?.fingerprint
			];
			Assert.equals(alone.join(','), shared.join(','));
			Assert.notEquals(alone[0], alone[1], 'the outside classpath is in the second key alone');
		}
		CliFixture.removeDir(dir);
		CliFixture.removeDir(ext);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A verdict whose sources stood while a file beside them moved during the compile is kept for its own checkout, and for no other. */
	@:pin('control')
	@:killer('M-ORACLE-VERDICT-MOVED-DATA-SHARED')
	public function testAVerdictTakenWhileAFileBesideTheSourcesMovedIsNotShared(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final defines: Array<String> = ['MOVED'];
		final before: Null<String> = OracleCache.fingerprint('check.hxml', dir, defines);
		if (before == null) {
			skipNoFingerprint(dir);
			return;
		}
		final still: String = CliFixture.writeDir(
			'oraclecache',
			[ for (name in ['Good.hx', 'check.hxml', 'apq.json', 'only.txt']) { name: name, source: File.getContent('$dir/$name') } ]
		);
		Assert.equals(before, OracleCache.fingerprint('check.hxml', still, defines), 'the two checkouts hold one content');
		File.saveContent('$dir/only.txt', 'moved');
		Assert.isTrue(OracleCache.storeIfUnchanged('check.hxml', dir, before, Confirmed, defines, null, ['$dir/Good.hx']));
		Assert.notNull(OracleCache.lookup('check.hxml', dir, before, defines), 'the checkout that compiled reads it back');
		Assert.isNull(OracleCache.lookup('check.hxml', still, before, defines), 'the other one compiles');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(still);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A stored verdict replaces the one before it by a rename, so a run reading that one at the same moment still reads it whole. */
	@:pin('control')
	@:killer('M-ORACLE-VERDICT-WRITTEN-IN-PLACE')
	public function testAVerdictIsReplacedWhole(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final print: Null<String> = OracleCache.fingerprint('check.hxml', dir);
		if (print == null) {
			skipNoFingerprint(dir);
			return;
		}
		OracleCache.store('check.hxml', dir, print, Rejected('first'));
		final path: String = OracleCache.cacheFile('check.hxml', dir, print);
		final reading: sys.io.FileInput = File.read(path);
		OracleCache.store('check.hxml', dir, print, Rejected('second'));
		Assert.stringContains('first', reading.readAll().toString(), 'the open file is still the first');
		reading.close();
		Assert.stringContains('second', File.getContent(path));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A verdict no other checkout may read, its fingerprint naming the sources alone or its text the root itself, answers the one
	 * configuration of the one checkout it was taken in, word for word.
	 */
	public function testAnUnsharedVerdictAnswersItsOwnCheckoutAlone(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final other: String = writeLintDir(VALID);
		final defines: Array<String> = ['GRID_MODE'];
		final sources: String = ContentHash.md5(dir);
		final named: String = '$dir/Good.hx:1: characters 1-2 : refused';
		OracleCache.store('check.hxml', dir, sources, Rejected(named), defines);
		Assert.isTrue(rejects(OracleCache.lookup('check.hxml', dir, sources, defines), named));
		Assert.isNull(OracleCache.lookup('check.hxml', dir, sources), 'another configuration of the hxml');
		Assert.isTrue(sys.FileSystem.exists(OracleCache.cacheFile('check.hxml', dir, sources, defines)));
		Assert.isFalse(sys.FileSystem.exists(OracleCache.cacheFile('check.hxml', dir, sources)));
		Assert.isNull(OracleCache.lookup('check.hxml', other, sources, defines), 'another checkout');
		final compared: String = '${ContentHash.md5(other)}-${ContentHash.md5('data')}';
		final bare: String = 'no table in $dir';
		OracleCache.store('check.hxml', dir, compared, Rejected(bare));
		Assert.isTrue(rejects(OracleCache.lookup('check.hxml', dir, compared), bare));
		Assert.isNull(OracleCache.lookup('check.hxml', other, compared), 'a text that names the root of its checkout');
		CliFixture.removeDir(dir);
		CliFixture.removeDir(other);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A verdict answers its checkout whatever the files beside the sources hold now, until the checkout has another one: from then on
	 * only for the files it was taken with.
	 */
	public function testAnEarlierVerdictAnswersOnlyForTheFilesItWasTakenWith(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final sources: String = ContentHash.md5(dir);
		final first: String = '$sources-${ContentHash.md5('one')}';
		final changed: String = '$sources-${ContentHash.md5('two')}';
		OracleCache.store('check.hxml', dir, first, Rejected('first'));
		Assert.isTrue(rejects(OracleCache.lookup('check.hxml', dir, changed), 'first'));
		OracleCache.store('check.hxml', dir, '${ContentHash.md5('$dir edited')}-${ContentHash.md5('one')}', Confirmed);
		Assert.isNull(OracleCache.lookup('check.hxml', dir, changed), 'the files may have changed since');
		Assert.isTrue(rejects(OracleCache.lookup('check.hxml', dir, first), 'first'));
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A forgotten last verdict answers its checkout for the files it was taken with alone, and another configuration of the hxml
	 * keeps its own.
	 */
	@:pin('control')
	@:killer('M-ORACLE-SLOTS-FORGET-NOBODY')
	public function testAForgottenVerdictIsOfItsConfigurationAlone(): Void {
		#if (sys || nodejs)
		final dir: String = writeLintDir(VALID);
		final defines: Array<String> = ['GRID_MODE'];
		final first: String = '${ContentHash.md5(dir)}-${ContentHash.md5('one')}';
		final changed: String = '${ContentHash.md5(dir)}-${ContentHash.md5('two')}';
		for (configuration in [defines, []]) OracleCache.store('check.hxml', dir, first, Confirmed, configuration);
		OracleCache.forget({ hxml: 'check.hxml', dir: dir, defines: defines });
		Assert.isNull(OracleCache.lookup('check.hxml', dir, changed, defines));
		Assert.notNull(OracleCache.lookup('check.hxml', dir, first, defines), 'the very content');
		Assert.notNull(OracleCache.lookup('check.hxml', dir, changed, []), 'the hxml without the define');
		CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The paths an hxml has the compiler write are those of its target flags and of the two descriptions of the program,
	 * with one dash or two.
	 */
	public function testHxmlRefsReadsTheOutputs(): Void {
		final refs: HxmlRefs = OracleCache.hxmlRefs(
			'-js bin/a.js\n--next\n--cpp\nout\n--jvm b.jar\n--xml t.xml\n--json t.json\n-D js\n-main js\n--cmd haxe -js c.js\n'
		);
		Assert.same(['bin/a.js', 'out', 'b.jar', 't.xml', 't.json'], refs.outputs);
	}

	/** A checkout whose files cannot be compared, one with a repository nested in it, answers no other, alike as their sources are. */
	public function testACheckoutThatCannotBeComparedSharesNoVerdict(): Void {
		#if (sys || nodejs)
		final dirs: Array<String> = [
			for (_ in 0...2)
				CliFixture.writeTree('oraclecache_nested', [
					{ name: 'Good.hx', source: VALID },
					{ name: 'check.hxml', source: HXML },
					{ name: 'nested/table.txt', source: '1' }
				])
		];
		for (dir in dirs) for (root in [dir, '$dir/nested']) CliFixture.git(root, ['init', '-q']);
		final print: Null<String> = OracleCache.fingerprint('check.hxml', dirs[0]);
		if (print == null) {
			Assert.pass('no fingerprint on this host — skipped');
		} else {
			Assert.equals(print, OracleCache.fingerprint('check.hxml', dirs[1]), 'their sources are alike');
			OracleCache.store('check.hxml', dirs[0], print, Confirmed);
			Assert.notNull(OracleCache.lookup('check.hxml', dirs[0], print));
			Assert.isNull(OracleCache.lookup('check.hxml', dirs[1], print));
		}
		for (dir in dirs) CliFixture.removeDir(dir);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Whether `outcome` is the rejection that printed `errors`. */
	private function rejects(outcome: Null<OracleOutcome>, errors: String): Bool {
		return switch outcome {
			case Rejected(printed): printed == errors;
			case _: false;
		};
	}

	#if (sys || nodejs)
	/**
	 * A fixture project: one source, a `-cp .` hxml naming it, and an `apq.json` pointing the oracle at that hxml. A file of a
	 * random text beside them keeps the verdict of one fixture from answering another of the same sources.
	 */
	private function writeLintDir(main: String): String {
		return CliFixture.writeDir('oraclecache', [
			{ name: 'Good.hx', source: main },
			{ name: 'check.hxml', source: HXML },
			{ name: 'apq.json', source: CONFIG },
			{ name: 'only.txt', source: '${Std.random(0x7fffffff)}' }
		]);
	}

	/** Pass-and-clean-up for a host where no fingerprint can be derived (no `haxe`): the caller still owns the `return`. */
	private function skipNoFingerprint(dir: String): Void {
		Assert.pass('no fingerprint on this host — skipped');
		CliFixture.removeDir(dir);
	}

	/**
	 * Whether the cache these scenarios pin is live at all, reporting the skip itself when
	 * it is not. `APQ_NO_ORACLE_CACHE` declines the cache process-wide, and no claim about
	 * REUSE can be made under it — so skipping is the honest answer. The alternative is a
	 * suite that goes red for anyone who exports the documented opt-out, which is exactly
	 * how this guard was found.
	 */
	private function cacheDeclined(): Bool {
		if (!EnvFlag.isSet('APQ_NO_ORACLE_CACHE')) return false;
		Assert.pass('APQ_NO_ORACLE_CACHE declines the cache — skipped');
		return true;
	}

	/** Whether this host has a `haxe` that answers at all — the skip gate every compiler-dependent test opens with. */
	private function oracleWorks(): Bool {
		final dir: String = CliFixture.writeDir(
			'oraclecacheprobe', [{ name: 'Good.hx', source: VALID }, { name: 'check.hxml', source: HXML }]
		);
		final ok: Bool = CompilerOracle.typecheck('check.hxml', dir).match(Confirmed);
		CliFixture.removeDir(dir);
		return ok;
	}
	#end

}
