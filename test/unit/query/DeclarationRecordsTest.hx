package unit.query;

import anyparse.query.CachingGrammarPlugin;
import anyparse.query.DeclarationRecords;
import anyparse.query.ProjectParseStore;
import anyparse.query.SymbolIndex;
import unit.cli.CliFixture;

/**
 * The symbol indexes of one run hold one set of records per file text: a run builds several near-full indexes, and each
 * holding its own copy of every member is what the lint heap paid for.
 */
class DeclarationRecordsTest extends Test {

	private static final SOURCE: String = 'package held.records;\n\nclass Held {\n\n\tpublic var kept: Int = 0;\n\n'
		+ '\tpublic function take(count: Int): String return "";\n\n}\n';

	private static final EDITED: String = 'package held.records;\n\nclass Held {\n\n\tpublic var other: Int = 0;\n\n}\n';

	/** Declarations that give the lists and the optional facts of a record values of their own. */
	private static final RICH: String = 'package held.rich;\n\nimport held.other.Base as Root;\nusing StringTools;\n\n'
		+ '@:access(held.other.Secret) @:build(held.Tool.make()) class Rich<T:String, U> extends Root<T> implements held.First implements '
		+ 'Second {\n\n\t@:overload(function(a:Int):Int {})\n\t@:keep public static inline function take<V:Int>(first: Array<String>, '
		+ '?second: Int, ...rest: Float): String return "";\n\n\tprivate var kept(get, never): Int;\n\n\tfunction get_kept(): Int return '
		+ '0;\n\n\tpublic final start: Int = 1;\n\n}\n\n@:forward(length, push) abstract Wrap(Array<Int>) '
		+ 'from Array<Int> to Iterable<Int> {\n\n\t@:op(A + B) static function add(a: Wrap, b: Wrap): Wrap return a;\n\n\t@:from static '
		+ 'function of(value: Int): Wrap return [value];\n\n}\n\ntypedef Alias = held.other.Thing<Int>;\n\nfunction loose() return 0;\n';

	/** How many files the heap reading holds the declarations of. */
	private static final HELD_FILES: Int = 1000;

	/**
	 * The resolution index and an index over a file list of the same run answer from the same declaration records, each through
	 * a `FileInfo` of its own, so the ambient imports one gives a file are not the other's.
	 */
	@:pin('control')
	@:killer('M-DECLARATION-RECORDS-NOT-HELD')
	@:killer('M-DECLARATION-RECORDS-ONE-WRAPPER')
	public function testIndexesOfOneRunShareAFilesDeclarations(): Void {
		final plugin: CachingGrammarPlugin = scoped('held/records/Held.hx', SOURCE);
		final wide: Null<FileInfo> = plugin.resolutionIndex()?.fileInfo('held/records/Held.hx');
		final narrow: Null<FileInfo> = plugin.indexOver([
			{ file: 'held/records/Held.hx', source: SOURCE },
			{ file: 'held/records/Other.hx', source: 'package held.records;\n\nclass Other {}\n' }
		])
			.fileInfo('held/records/Held.hx');
		Assert.notNull(wide);
		Assert.notNull(narrow);
		if (wide == null || narrow == null) return;
		Assert.equals(2, narrow.types[0].members.length);
		Assert.isTrue(wide.types[0] == narrow.types[0], 'one record per file text, whichever index of the run holds it');
		narrow.ambientImports = [{ file: 'held/import.hx', imports: [] }];
		Assert.equals(0, wide.ambientImports.length, 'the ambient imports are the index\'s own');
	}

	/** The project index and the index a `--fix` pass rebuilds take the records the run already holds. */
	@:pin('control')
	@:killer('M-PROJECT-INDEX-OWN-RECORDS')
	@:killer('M-REBUILT-INDEX-OWN-RECORDS')
	public function testTheProjectAndTheRebuiltIndexTakeTheHeldRecords(): Void {
		final file: String = 'held/records/Held.hx';
		final plugin: CachingGrammarPlugin = scoped(file, SOURCE, [{
			file: 'held/records/Other.hx',
			source: 'package held.records;\n\nclass Other {}\n'
		}]);
		final held: Null<TypeDeclInfo> = plugin.resolutionIndex()?.fileInfo(file)?.types[0];
		Assert.notNull(held);
		Assert.isTrue(held == plugin.projectIndex()?.fileInfo(file)?.types[0], 'the project index');
		plugin.rebuildResolutionIndex([{ file: file, source: SOURCE }]);
		Assert.isTrue(held == plugin.resolutionIndex()?.fileInfo(file)?.types[0], 'the index a pass rebuilt');
	}

	/** An index over other text at the same path holds that text's declarations, and leaves the earlier index its own. */
	@:pin('control')
	@:killer('M-DECLARATION-RECORDS-IGNORE-TEXT')
	public function testAnotherTextAtThePathIsAnotherRecord(): Void {
		final plugin: CachingGrammarPlugin = scoped('held/records/Held.hx', SOURCE);
		final before: Null<FileInfo> = plugin.resolutionIndex()?.fileInfo('held/records/Held.hx');
		final after: Null<FileInfo> = plugin.indexOver([{ file: 'held/records/Held.hx', source: EDITED }]).fileInfo('held/records/Held.hx');
		Assert.same(['kept', 'take'], before?.types[0].members.map(member -> member.name));
		Assert.same(['other'], after?.types[0].members.map(member -> member.name));
	}

	/** A record held for the run says what the store's own record of the file says, field for field. */
	@:pin('control')
	@:killer('M-DECLARATION-RECORDS-DROP-A-LIST')
	public function testAHeldRecordKeepsEveryField(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('declarationrecordsrich', RICH);
		final store: ProjectParseStore = new ProjectParseStore('haxe', Math.POSITIVE_INFINITY);
		Assert.equals(1, indexed(file, new CachingGrammarPlugin(new HaxeQueryPlugin()), store));
		final written: Null<FileInfo> = store.declarations(file, RICH);
		Assert.notNull(written, 'the build kept the declarations');
		if (written == null) return;
		Assert.equals(3, written.types.length);
		Assert.same(written, new DeclarationRecords().take(file, RICH, store));
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** A record one build's write budget kept out of the store is written by the next build's store, once. */
	@:pin('control')
	@:killer('M-DECLARATION-RECORDS-NEVER-OFFERED')
	public function testARecordTheBudgetRefusedReachesTheNextStore(): Void {
		#if (sys || nodejs)
		final file: String = CliFixture.write('declarationrecordsbudget', RICH);
		final records: DeclarationRecords = new DeclarationRecords();
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		Assert.equals(1, indexed(file, plugin, null, records));
		final next: ProjectParseStore = new ProjectParseStore('haxe', Math.POSITIVE_INFINITY);
		Assert.isNull(next.declarations(file, RICH), 'a build without a store wrote nothing');
		Assert.equals(1, indexed(file, plugin, next, records));
		Assert.equals(1, indexed(file, plugin, next, records));
		Assert.equals(1, next.written(), 'the held record is written once');
		Assert.notNull(next.declarations(file, RICH), 'and the store holds it');
		#else
		Assert.pass('non-sys target');
		#end
	}

	/** Records held for the run take well under the heap the same records take as the store decodes them. */
	@:pin('control')
	@:killer('M-DECLARATION-RECORDS-HELD-AS-DECODED')
	public function testHeldRecordsTakeLessHeapThanDecodedOnes(): Void {
		#if nodejs
		final file: String = 'held/rich/Rich.hx';
		final index: SymbolIndex = SymbolIndex.build([{ file: file, source: RICH }], new CachingGrammarPlugin(new HaxeQueryPlugin()));
		final text: String = haxe.Serializer.run(index.fileInfo(file));
		final decode: Int -> FileInfo = i -> {
			final info: FileInfo = haxe.Unserializer.run(text);
			{
				file: '$i.hx',
				pkg: info.pkg,
				module: info.module,
				imports: info.imports,
				types: info.types,
				ambientImports: info.ambientImports,
				ambientImportsBounded: info.ambientImportsBounded,
				accessGrants: info.accessGrants,
				reifications: info.reifications,
				moduleFields: info.moduleFields
			};
		};
		final empty: Int = liveHeap();
		final decoded: Array<FileInfo> = [ for (i in 0...HELD_FILES) decode(i) ];
		final asDecoded: Int = liveHeap() - empty;
		Assert.equals(HELD_FILES, decoded.length);
		decoded.resize(0);

		final before: Int = liveHeap();
		final records: DeclarationRecords = new DeclarationRecords();
		for (i in 0...HELD_FILES) records.hold(decode(i), text, false);
		final asHeld: Int = liveHeap() - before;
		Assert.notNull(records.take('0.hx', text, null), 'the records are still held');
		Assert.isTrue(asHeld * 4 < asDecoded * 3, 'held: $asHeld bytes, as decoded: $asDecoded');
		#else
		Assert.pass('the heap is read on node');
		#end
	}

	/**
	 * A fresh plugin whose resolution scope is `file` as the report, and `projectRoots`.
	 */
	private static function scoped(
		file: String, source: String, ?projectRoots: Array<{ file: String, source: String }>
	): CachingGrammarPlugin {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		plugin.setResolutionScope({
			declared: true,
			sources: () -> {
				report: [{ file: file, source: source }],
				projectRoots: projectRoots ?? [],
				library: new LibrarySources([]),
				rootsMatched: true,
				rootsAllMatched: true
			}
		});
		return plugin;
	}

	/** How many files an index over `file` alone, holding `RICH`, has when built with `store` and `records` around it. */
	private static function indexed(
		file: String, plugin: CachingGrammarPlugin, store: Null<ProjectParseStore>, ?records: DeclarationRecords
	): Int {
		return SymbolIndex.build([{ file: file, source: RICH }], plugin, null, store, records).allFiles().length;
	}

	#if nodejs
	/** The heap in use after a forced full collection, in bytes. */
	private static function liveHeap(): Int {
		js.node.V8.setFlagsFromString('--expose-gc');
		final collect: () -> Void = js.node.Vm.runInNewContext('gc', {});
		collect();
		collect();
		return js.node.V8.getHeapStatistics().used_heap_size;
	}
	#end

}
