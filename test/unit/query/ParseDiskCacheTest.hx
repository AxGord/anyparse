package unit.query;

import anyparse.query.CachingGrammarPlugin;
import anyparse.query.ParseDiskCache;
import anyparse.query.ProjectParseStore;
import anyparse.query.QueryNode;
import anyparse.query.SharedParseTier;
import anyparse.query.SpanTypeInfoProvider.SpanTypeInfo;
import anyparse.query.SymbolIndex;
import anyparse.runtime.Span;
#if (sys || nodejs)
import anyparse.core.TempScratch;
import sys.FileSystem;
import sys.io.File;
#end
import unit.cli.CliFixture;

using StringTools;

/**
 * The disk level under the resolution library's parse tier (`ParseDiskCache`): a tree and a span-info bundle written by
 * one process and read by the next. What it must keep is that a read gives back exactly what a parse gave, and that
 * anything it is unsure of is a miss — a changed source, a torn file, an off switch — never a stale answer.
 */
class ParseDiskCacheTest extends Test {

	private static final SOURCE: String = 'package disk.cache;\n\nimport disk.Other.Kept as Alias;\n\nclass Holder<T> {\n\n'
		+ '\tvar items: Array<Int> = [];\n\n\tpublic function pick<U>(source: Map<String, T>, key: '
		+ 'String): Null<U> {\n\t\tfinal made = new Map<String, Int>();\n\t\treturn null;\n\t}\n\n}\n';

	private static final OTHER: String = 'package disk.cache;\n\nclass Holder {\n\n\tpublic function new() {}\n\n}\n';

	/**
	 * A stored tree and bundle come back as what a parse gave: every node field, the declared-type and target slots, each
	 * node's own tokens, every map.
	 */
	@:pin('control')
	@:killer('M-DISK-CACHE-DROPS-TOKENS')
	public function testReadGivesBackWhatTheParseGave(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcacheround', SOURCE);
		final parsing: CachingGrammarPlugin = plugin();
		final tree: QueryNode = parsing.parseFile(SOURCE);
		final spans: SpanTypeInfo = parsing.spanTypeInfo(SOURCE);
		new ParseDiskCache('haxe').store(file, SOURCE, tree, spans);

		final read: Null<StoredProjections> = new ParseDiskCache('haxe').lookup(file, SOURCE);
		Assert.notNull(read, 'a second instance — a second process — finds the entry');
		if (read == null) return;
		Assert.isTrue(sameTree(tree, read.tree), 'the tree is node for node the parsed one');
		Assert.equals(haxe.Serializer.run(spans), haxe.Serializer.run(read.spans), 'every span-info map is the parsed one');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** An entry is the text it was made from: other text at its path misses, and storing it replaces the entry. */
	public function testChangedSourceMissesAndReplacesTheEntry(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachechange', SOURCE);
		final cache: ParseDiskCache = stored(file, SOURCE);
		Assert.isNull(cache.lookup(file, OTHER), 'text that is not what the entry was made from misses');
		Assert.notNull(cache.lookup(file, SOURCE), 'the entry itself is still there');

		final entriesBefore: Int = entryFiles().length;
		final parsing: CachingGrammarPlugin = plugin();
		cache.store(file, OTHER, parsing.parseFile(OTHER), parsing.spanTypeInfo(OTHER));
		Assert.equals(entriesBefore, entryFiles().length, 'the new text replaced the path\'s entry instead of adding one');
		Assert.isNull(cache.lookup(file, SOURCE), 'the old text now misses');
		Assert.notNull(cache.lookup(file, OTHER), 'the new text hits');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A damaged entry — cut short, or not a cache file at all — is a miss, never an error or a partial tree. */
	public function testDamagedEntryMisses(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachetorn', SOURCE);
		final before: Array<String> = entryFiles();
		final cache: ParseDiskCache = stored(file, SOURCE);
		final entry: Null<String> = entryFiles().filter(path -> !before.contains(path)).pop();
		Assert.notNull(entry, 'the entry just stored is on disk');
		if (entry == null) return;
		final whole: String = File.getContent(entry);

		final first: Int = whole.indexOf('\n');
		final second: Int = whole.indexOf('\n', first + 1);
		File.saveContent(entry, whole.substr(0, first + 1 + Std.int((second - first) / 2)));
		Assert.isNull(cache.lookup(file, SOURCE), 'an entry cut inside the tree section misses');
		File.saveContent(entry, whole.substr(0, second + 1 + Std.int((whole.length - second) / 2)));
		Assert.isNull(cache.lookup(file, SOURCE), 'an entry cut inside the span-info section misses');
		File.saveContent(entry, 'not a cache file');
		Assert.isNull(cache.lookup(file, SOURCE), 'a foreign file misses');
		File.saveContent(entry, whole);
		Assert.notNull(cache.lookup(file, SOURCE), 'the whole entry hits again');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A damaged declarations record — cut short, not a record at all, or another file's with the same bytes — answers null,
	 * and the next build derives the file's declarations again instead of throwing.
	 */
	@:pin('control')
	@:killer('M-DECLARATIONS-DECODE-UNGUARDED')
	public function testDamagedDeclarationsRecordIsDerivedAgain(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachedeclarationstorn', SOURCE);
		final twin: String = CliFixture.write('diskcachedeclarationstwin', SOURCE);
		final files: Array<{ file: String, source: String }> = [{ file: file, source: SOURCE }];
		final before: Array<String> = entryFiles();
		final fromParse: String = haxe.Serializer.run(
			SymbolIndex.build(files, plugin(), null, new ProjectParseStore('haxe', Math.POSITIVE_INFINITY)).allFiles()
		);
		final record: Null<String> = entryFiles().filter(path -> !before.contains(path) && path.endsWith('.declarations')).pop();
		final beforeTwin: Array<String> = entryFiles();
		Assert.equals(
			1, indexed([{ file: twin, source: SOURCE }], new ProjectParseStore('haxe', Math.POSITIVE_INFINITY)),
			'the twin build indexes its file'
		);
		final twinRecord: Null<String> = entryFiles().filter(path -> !beforeTwin.contains(path) && path.endsWith('.declarations')).pop();
		Assert.notNull(record, 'the build stored the declarations record');
		Assert.notNull(twinRecord, 'and the twin build its own');
		if (record == null || twinRecord == null) return;
		final whole: String = File.getContent(record);
		final header: String = whole.substr(0, whole.indexOf('\n') + 1);

		File.saveContent(record, whole.substr(0, header.length + Std.int((whole.length - header.length) / 2)));
		Assert.isNull(new ProjectParseStore('haxe').declarations(file, SOURCE), 'a record cut short answers null');
		File.saveContent(record, '${header}not a record');
		Assert.isNull(new ProjectParseStore('haxe').declarations(file, SOURCE), 'a record that does not decode answers null');
		File.saveContent(record, File.getContent(twinRecord));
		Assert.isNull(new ProjectParseStore('haxe').declarations(file, SOURCE), 'another file\'s record answers null');
		Assert.equals(
			fromParse, haxe.Serializer.run(SymbolIndex.build(files, plugin(), null, new ProjectParseStore('haxe')).allFiles()),
			'and the next build derives the declarations a parse gives'
		);
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** `APQ_PARSE_CACHE=0` reads nothing and writes nothing. */
	public function testSwitchedOffCacheStoresAndReadsNothing(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcacheoff', SOURCE);
		final on: ParseDiskCache = stored(file, SOURCE);
		Sys.putEnv('APQ_PARSE_CACHE', '0');
		final off: ParseDiskCache = new ParseDiskCache('haxe');
		final writtenFile: String = CliFixture.write('diskcacheoffwritten', SOURCE);
		final parsing: CachingGrammarPlugin = plugin();
		off.store(writtenFile, SOURCE, parsing.parseFile(SOURCE), parsing.spanTypeInfo(SOURCE));
		final readOff: Null<StoredProjections> = off.lookup(file, SOURCE);
		Sys.putEnv('APQ_PARSE_CACHE', '1');

		Assert.isNull(readOff, 'a switched-off cache misses an entry that is there');
		Assert.notNull(on.lookup(file, SOURCE), 'the entry is still there');
		Assert.isNull(new ParseDiskCache('haxe').lookup(writtenFile, SOURCE), 'a switched-off cache stored nothing');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * The tier reads the disk level before it parses: a second tier — a stand-in for the next process, whose memory holds
	 * nothing — takes the entry the first one stored, and the library parse count does not move for it. It reads the entry
	 * when the source is first served, not when the library is promoted.
	 */
	@:pin('control')
	@:killer('M-PROMOTE-READS-EVERY-STORED-TREE')
	public function testTierFillsFromTheDiskLevelInsteadOfParsing(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachetier', SOURCE);
		final disk: ParseDiskCache = new ParseDiskCache('haxe');
		final parsing: CachingGrammarPlugin = plugin();

		final first: SharedParseTier = new SharedParseTier('disk-cache-tier-first', disk);
		final parsesBefore: Int = SharedParseTier.libraryParses;
		first.promote(new LibrarySources([{ file: file, source: SOURCE }]), parsing);
		Assert.equals(1, SharedParseTier.libraryParses - parsesBefore, 'the first tier parsed the library source');

		final second: SharedParseTier = new SharedParseTier('disk-cache-tier-second', disk);
		final parsesAfterFirst: Int = SharedParseTier.libraryParses;
		final hitsBefore: Int = SharedParseTier.diskHits;
		second.promote(new LibrarySources([{ file: file, source: SOURCE }]), parsing);
		Assert.equals(hitsBefore, SharedParseTier.diskHits, 'the second tier read nothing up front');
		Assert.equals(parsesAfterFirst, SharedParseTier.libraryParses, 'and parsed nothing into the library');
		final served: Null<QueryNode> = second.servedParse(SOURCE);
		Assert.equals(1, SharedParseTier.diskHits - hitsBefore, 'the first serve took the stored projections');
		Assert.notNull(served, 'the second tier serves the source');
		if (served != null) Assert.isTrue(sameTree(parsing.parseFile(SOURCE), served), 'with the tree a parse gives');
		Assert.notNull(second.servedSpanInfo(SOURCE), 'and its span info');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A library file the disk level holds for other bytes is deferred like any held file, but its first serve misses: the
	 * wrapper parses the current source and never serves the tree stored for the old one.
	 */
	@:pin('control')
	@:killer('M-DISK-ENTRY-IGNORES-SOURCE')
	public function testChangedLibraryFileIsParsedNotServedStale(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachestale', SOURCE);
		final disk: ParseDiskCache = stored(file, SOURCE);
		final changed: String = SOURCE.replace('class Holder', 'class Changed');
		File.saveContent(file, changed);
		final library: LibrarySources = new LibrarySources([{ file: file, source: changed }]);

		final tier: SharedParseTier = new SharedParseTier('disk-cache-tier-stale', disk);
		final parsesBefore: Int = SharedParseTier.libraryParses;
		final hitsBefore: Int = SharedParseTier.diskHits;
		tier.promote(library, plugin());
		Assert.equals(parsesBefore, SharedParseTier.libraryParses, 'the held library file is deferred, not parsed');
		Assert.isNull(tier.servedParse(changed), 'its first serve misses');
		Assert.isNull(tier.servedSpanInfo(changed), 'and so does its span info');
		Assert.equals(hitsBefore, SharedParseTier.diskHits, 'the entry stored for the old bytes is not taken');

		final wrapper: CachingGrammarPlugin = plugin();
		wrapper.setResolutionScope({
			declared: true,
			sources: () -> {
				report: [],
				projectRoots: [],
				library: library,
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		Assert.notNull(wrapper.resolutionFiles(), 'the wrapper promotes its library');
		final served: QueryNode = wrapper.parseFile(changed);
		Assert.equals(hitsBefore, SharedParseTier.diskHits, 'the wrapper takes no stored entry either');
		Assert.isTrue(sameTree(plugin().parseFile(changed), served), 'it gives the tree of the current source');
		Assert.isFalse(sameTree(plugin().parseFile(SOURCE), served), 'not the stored one');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * Making this engine's directory sweeps the directories of other engines the cache left behind: one whose `.used` marker is
	 * past the idle limit goes with its entries, one with a fresh marker stays, and one with no marker is not judged.
	 */
	public function testNewEngineDirectorySweepsOnlyIdleOnes(): Void {
		#if nodejs
		withPrivateTemp(root -> {
			final idle: String = '$root/apq-parse-cache-idle';
			final fresh: String = '$root/apq-parse-cache-fresh';
			final bare: String = '$root/apq-parse-cache-bare';
			for (directory in [idle, fresh, bare]) FileSystem.createDirectory(directory);
			File.saveContent('$idle/entry', 'left behind');
			File.saveContent('$idle/.used', '');
			File.saveContent('$fresh/.used', '');
			final longAgo: Date = Date.fromTime(Date.now().getTime() - 2 * 3600 * 1000);
			js.node.Fs.utimesSync('$idle/.used', longAgo, longAgo);

			final file: String = CliFixture.write('diskcachesweep', SOURCE);
			new ParseDiskCache('haxe').lookup(file, SOURCE);

			Assert.isFalse(FileSystem.exists(idle), 'a directory idle past the limit is removed with its entries');
			Assert.isTrue(FileSystem.exists(fresh), 'a directory used a moment ago stays');
			Assert.isTrue(FileSystem.exists(bare), 'a directory with no marker is not judged');
			final kept: Array<String> = FileSystem.readDirectory(root).filter(name -> name.startsWith('apq-parse-cache-'));
			Assert.equals(3, kept.length, 'the two survivors and this engine\'s new directory');
		});
		#else
		Assert.pass('mtime cannot be set outside node');
		#end
	}

	/** A directory that cannot be made — its name taken by a plain file — leaves the cache a silent miss, never an error. */
	public function testUnwritableEngineDirectoryIsAMissNotAnError(): Void {
		#if (sys || nodejs)
		withPrivateTemp(root -> {
			final file: String = CliFixture.write('diskcacheblocked', SOURCE);
			Assert.notNull(stored(file, SOURCE).lookup(file, SOURCE), 'the cache works while its directory can be made');
			final names: Array<String> = [ for (name in FileSystem.readDirectory(root)) if (name.startsWith('apq-parse-cache-')) name ];
			Assert.equals(1, names.length, 'the engine directory was made under the private root');
			final taken: String = '$root/${names[0]}';
			CliFixture.removeDir(taken);
			File.saveContent(taken, 'a plain file holds the name');

			final blocked: ParseDiskCache = new ParseDiskCache('haxe');
			Assert.isNull(blocked.lookup(file, SOURCE), 'a lookup in a directory that cannot be made misses');
			final parsing: CachingGrammarPlugin = plugin();
			blocked.store(file, SOURCE, parsing.parseFile(SOURCE), parsing.spanTypeInfo(SOURCE));
			Assert.isNull(blocked.lookup(file, SOURCE), 'a store there is silent and keeps nothing');
			Assert.equals('a plain file holds the name', File.getContent(taken), 'the occupant is left as it was');
		});
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A file a build parsed is served to the next build from the store with no parse; a file whose text changed is parsed again. */
	public function testProjectFilesAreServedFromTheStoreOnTheNextBuild(): Void {
		#if (sys || nodejs)
		final first: String = CliFixture.write('diskcacheprojecta', SOURCE);
		final second: String = CliFixture.write('diskcacheprojectb', OTHER);
		final roots: Array<{ file: String, source: String }> = [{ file: first, source: SOURCE }, { file: second, source: OTHER }];
		final cold: ProjectParseStore = new ProjectParseStore('haxe', Math.POSITIVE_INFINITY);
		Assert.equals(2, indexed(roots, cold), 'the cold build indexes both files');
		Assert.equals(4, cold.written(), 'the cold build wrote the parse and the declarations of both files');

		final parsesBefore: Int = SharedParseTier.innerParses;
		final spansBefore: Int = SharedParseTier.innerSpanParses;
		final warm: ProjectParseStore = new ProjectParseStore('haxe');
		Assert.equals(2, indexed(roots, warm), 'the warm build indexes both files');
		Assert.equals(parsesBefore, SharedParseTier.innerParses, 'the warm build parsed nothing');
		Assert.equals(spansBefore, SharedParseTier.innerSpanParses, 'the warm build span-parsed nothing');
		Assert.equals(0, warm.written(), 'a file the store held is not written again');

		final edited: Array<{ file: String, source: String }> = [{ file: first, source: '$OTHER// edited\n' }, roots[1]];
		Assert.equals(2, indexed(edited, new ProjectParseStore('haxe', Math.POSITIVE_INFINITY)), 'the edited project indexes');
		Assert.isTrue(SharedParseTier.innerParses > parsesBefore, 'a file whose text changed is parsed again');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/**
	 * A store holding a file's declarations for its bytes spares the build the parse: with the parse entry gone, the warm build
	 * parses nothing and holds the declarations the cold build extracted.
	 */
	@:pin('control')
	@:killer('M-DECLARATIONS-RECORD-NEVER-HITS')
	public function testStoredDeclarationsStandInForTheParse(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcachedeclarations', SOURCE);
		final files: Array<{ file: String, source: String }> = [{ file: file, source: SOURCE }];
		final before: Array<String> = entryFiles();
		final cold: ProjectParseStore = new ProjectParseStore('haxe', Math.POSITIVE_INFINITY);
		final fromParse: String = haxe.Serializer.run(SymbolIndex.build(files, plugin(), null, cold).allFiles());
		Assert.notNull(cold.declarations(file, SOURCE), 'the cold build kept the declarations');
		Assert.isNull(cold.declarations(file, OTHER), 'which answer only for the bytes they came from');
		for (entry in entryFiles()) if (!before.contains(entry) && !entry.endsWith('.declarations')) FileSystem.deleteFile(entry);

		final parsesBefore: Int = SharedParseTier.innerParses;
		final warm: SymbolIndex = SymbolIndex.build(files, plugin(), null, new ProjectParseStore('haxe'));
		Assert.equals(parsesBefore, SharedParseTier.innerParses, 'the warm build parsed nothing');
		Assert.equals(fromParse, haxe.Serializer.run(warm.allFiles()), 'and holds what the parse gave');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A plugin's resolution index is built over the store: it keeps the declarations of its files, and the next process's reads them. */
	@:pin('control')
	@:killer('M-RESOLUTION-INDEX-WITHOUT-STORE')
	public function testResolutionIndexKeepsAndReadsTheDeclarations(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('diskcacheresolution', SOURCE);
		final first: CachingGrammarPlugin = scoped(file, SOURCE);
		Assert.notNull(first.resolutionIndex(), 'the first plugin builds its resolution index');
		Assert.notNull(new ProjectParseStore('haxe').declarations(file, SOURCE), 'and keeps the declarations of its file');

		final parsesBefore: Int = SharedParseTier.innerParses;
		Assert.equals(1, scoped(file, SOURCE).resolutionIndex()?.allFiles().length, 'the next plugin indexes the file');
		Assert.equals(parsesBefore, SharedParseTier.innerParses, 'without parsing it');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A build writes at most its share of files, at least one, so repeated builds fill the store and the last one parses nothing. */
	@:pin('control')
	@:killer('M-PROJECT-STORE-IGNORES-BUDGET')
	public function testWriteBudgetFillsTheStoreOneStretchAtATime(): Void {
		#if (sys || nodejs)
		final sources: Array<String> = [SOURCE, OTHER, '$OTHER// third\n'];
		final files: Array<{ file: String, source: String }> = [
			for (i => source in sources) { file: CliFixture.write('diskcachebudget$i', source), source: source }
		];
		// Each file is two entries, its parse and its declarations.
		for (round in 0...2 * sources.length) {
			final store: ProjectParseStore = new ProjectParseStore('haxe', 0);
			Assert.equals(3, indexed(files, store), 'the build indexes every file');
			Assert.equals(1, store.written(), 'build ${round + 1} wrote exactly one entry under a zero budget');
		}
		final parsesBefore: Int = SharedParseTier.innerParses;
		final last: ProjectParseStore = new ProjectParseStore('haxe', 0);
		Assert.equals(3, indexed(files, last), 'the last build indexes every file');
		Assert.equals(parsesBefore, SharedParseTier.innerParses, 'after one build per file the store holds them all');
		Assert.equals(0, last.written(), 'and nothing is written again');
		#else
		Assert.pass('non-sys target');
		#end
	}

	private static function plugin(): CachingGrammarPlugin {
		return new CachingGrammarPlugin(new HaxeQueryPlugin());
	}

	/** A fresh plugin whose resolution scope is `file` alone, as the report. */
	private static function scoped(file: String, source: String): CachingGrammarPlugin {
		final scopedPlugin: CachingGrammarPlugin = plugin();
		scopedPlugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: [{ file: file, source: source }],
				projectRoots: [],
				library: new LibrarySources([]),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return scopedPlugin;
	}

	/** Whether two trees are the same tree: kind, name, span, type arguments, own tokens, declared type, every child, recursively. */
	private static function sameTree(a: QueryNode, b: QueryNode): Bool {
		final spanA: Null<Span> = a.span;
		final spanB: Null<Span> = b.span;
		if (
			a.kind != b.kind || a.name != b.name || a.target != b.target || a.typeArgCount != b.typeArgCount
			|| a.children.length != b.children.length
		)
			return false;
		if ((spanA == null) != (spanB == null) || (spanA != null && spanB != null && (spanA.from != spanB.from || spanA.to != spanB.to)))
			return false;
		if (a.tokenSpans().map(span -> span.toString()).join(',') != b.tokenSpans().map(span -> span.toString()).join(',')) return false;
		final typeA: Null<QueryNode> = a.type;
		final typeB: Null<QueryNode> = b.type;
		if ((typeA == null) != (typeB == null) || (typeA != null && typeB != null && !sameTree(typeA, typeB))) return false;
		for (i in 0...a.children.length) if (!sameTree(a.children[i], b.children[i])) return false;
		return true;
	}

	private static function stored(file: String, source: String): ParseDiskCache {
		final cache: ParseDiskCache = new ParseDiskCache('haxe');
		final parsing: CachingGrammarPlugin = plugin();
		cache.store(file, source, parsing.parseFile(source), parsing.spanTypeInfo(source));
		return cache;
	}

	/** The entry files of every engine directory under the scratch root. */
	private static function entryFiles(): Array<String> {
		final entries: Array<String> = [];
		#if (sys || nodejs)
		final root: String = TempScratch.root();
		final names: Array<String> = FileSystem.readDirectory(root);
		for (name in names) {
			final directory: String = '$root/$name';
			if (!name.startsWith('apq-parse-cache-') || !FileSystem.isDirectory(directory)) continue;
			final inside: Array<String> = FileSystem.readDirectory(directory);
			for (entry in inside) if (!entry.startsWith('.')) entries.push('$directory/$entry');
		}
		#end
		return entries;
	}

	/** Runs `body` with `TMPDIR` pointing at a fresh private directory, then puts `TMPDIR` back and removes the directory. */
	private static function withPrivateTemp(body: (root: String) -> Void): Void {
		#if (sys || nodejs)
		final before: Null<String> = Sys.getEnv('TMPDIR');
		final root: String = CliFixture.writeDir('diskcacheprivate', []);
		Sys.putEnv('TMPDIR', root);
		CliFixture.always(() -> {
			Sys.putEnv('TMPDIR', before ?? '');
			CliFixture.removeDir(root);
		}, () -> body(root));
		#end
	}

	/** How many files an index over `files` holds when built with `store` around it. */
	private static function indexed(files: Array<{ file: String, source: String }>, store: ProjectParseStore): Int {
		return SymbolIndex.build(files, plugin(), null, store).allFiles().length;
	}

}
