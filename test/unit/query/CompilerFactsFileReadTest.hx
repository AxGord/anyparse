package unit.query;

import anyparse.core.FileLines;
import anyparse.core.TempScratch;
import anyparse.query.CompilerFacts;
import anyparse.query.DumpText;
import anyparse.util.Compare;

using StringTools;

/**
 * `CompilerFacts` reads a facts file a record at a time (`FileLines`): while it parses, the live heap never holds the
 * file's whole text, and the table it builds is the one the same text read as a string builds.
 */
@:nullSafety(Strict)
class CompilerFactsFileReadTest extends Test {

	/** How many file records the large dump holds. */
	private static inline final RECORDS: Int = 8000;

	/** The length of the path each file record of the large dump carries. */
	private static inline final PATH: Int = 1000;

	/** Every how many file records the live heap is read. */
	private static inline final EVERY: Int = 2000;

	/** The share of the file's size the live heap may grow by while it is read. */
	private static inline final MAX_SHARE: Float = 0.25;

	/** How much more than a table read from its text a table read from the file may hold. */
	private static inline final MAX_RETAINED: Float = 1.1;

	private static final SOURCE: String = 'class A { function f() g(); }';

	/** A dump of every record kind, one node line holding a character outside Latin-1, with no newline after its end record. */
	private static final DUMP: String = [
		'{"k":"facts","v":1,"inline":true}',
		'{"k":"target","n":"js"}',
		'{"k":"file","i":0,"path":"B.hx"}',
		'{"k":"src","path":"A.hx","len":29,"md5":"00000000000000000000000000000000"}',
		'{"k":"type","id":"A","f":"A.hx","p":[0,29],"kind":"class","pack":""}',
		'{"k":"type","id":"P","f":"B.hx","p":[0,10],"kind":"typedef","pack":"","target":"{x:Int}"}',
		'{"k":"node","id":"A.f","f":"A.hx","p":[10,27],"kind":"method","owner":"A","t":"()->Void —",'
			+ '"calls":[{"t":"A.g","a":"FInstance","r":"A","rp":[23,24],"rt":"Void","p":[23,26]}]}',
		'{"k":"node","id":"A.g","f":"A.hx","p":[10,27],"kind":"method","owner":"A","t":"(café:Int)->Void","vars":[{"n":"x","t":"Int",'
			+ '"p":[0,6,7]}]}',
		'{"k":"end","nodes":2,"types":2}'
	].join('\n');

	@:pin('control')
	@:killer('M-FACTS-LINES-HELD')
	public function testAFactsFileIsNeverHeldWholeWhileItIsRead(): Void {
		#if nodejs
		final gc: () -> Void = js.Syntax.code("(require('v8').setFlagsFromString('--expose-gc'), require('vm').runInNewContext('gc'))");
		final path: String = large();
		final size: Float = sys.FileSystem.stat(path).size;
		gc();
		gc();
		final before: Float = heapUsed();
		final peak: Array<Float> = [0];
		final seen: Array<Int> = [0];
		final file: (String) -> String = p -> {
			if (++seen[0] % EVERY == 0) {
				gc();
				peak[0] = Math.max(peak[0], heapUsed() - before);
			}
			return 'kept';
		};
		final facts: CompilerFacts = CompilerFacts.create(f -> null, f -> f);
		final lines: FileLines = FileLines.open(path);
		facts.add({ name: 'one', text: lines, file: file });
		lines.close();
		sys.FileSystem.deleteFile(path);
		Assert.equals(1, facts.configurations.length);
		Assert.equals(RECORDS, seen[0]);
		Assert.isTrue(
			peak[0] < size * MAX_SHARE, 'the live heap grew by ${Math.round(peak[0])} bytes while a facts file of ${size} bytes was read'
		);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-FILE-LINES-LAST-UNENDED')
	public function testAFactsFileBuildsTheTableItsTextBuilds(): Void {
		#if (sys || nodejs)
		final path: String = written(DUMP);
		final lines: FileLines = FileLines.open(path);
		final read: CompilerFacts = table(lines);
		lines.close();
		sys.FileSystem.deleteFile(path);
		Assert.same(facts(table(DUMP)), facts(read));
		Assert.equals(0, read.dropped.length);
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-FACTS-BLANK-RECORD')
	public function testAFactsFileIsRefusedWhereItsTextIs(): Void {
		#if (sys || nodejs)
		final cut: String = DUMP.substring(0, DUMP.lastIndexOf('\n'));
		final future: String = DUMP.replace('{"k":"target"', '{"k":"future"');
		final blank: String = DUMP.replace('\n{"k":"target"', '\n\n{"k":"target"');
		final cases: Array<{ text: String, dropped: Array<String> }> = [
			{ text: cut, dropped: ['one: its facts file is not complete'] },
			{
				text: future,
				dropped: [
					'one: its facts file holds a record of the kind `future`, which no reader here knows'
				]
			},
			{ text: blank, dropped: ['one: its facts file holds a record of the kind ``, which no reader here knows'] },
			{ text: '$DUMP\n\n\n', dropped: [] }
		];
		for (c in cases) {
			final path: String = written(c.text);
			final lines: FileLines = FileLines.open(path);
			final read: CompilerFacts = table(lines);
			lines.close();
			sys.FileSystem.deleteFile(path);
			Assert.same(c.dropped, read.dropped.map(d -> '${d.name}: ${d.reason}'));
			Assert.same(c.dropped, table(c.text).dropped.map(d -> '${d.name}: ${d.reason}'));
		}
		#else
		Assert.pass();
		#end
	}

	public function testATableReadFromAFileHoldsNoMoreThanOneReadFromItsText(): Void {
		#if nodejs
		final gc: () -> Void = js.Syntax.code("(require('v8').setFlagsFromString('--expose-gc'), require('vm').runInNewContext('gc'))");
		final text: StringBuf = new StringBuf();
		text.add('{"k":"facts","v":1,"inline":true}\n');
		final pad: String = ''.lpad('x', 300);
		for (i in 0...RECORDS) {
			final mark: String = i == 0 ? '—' : 'x';
			final at: String = '[${i * 10},${i * 10 + 5}]';
			text.add('{"k":"node","id":"A.f$i","f":"A.hx","p":$at,"kind":"method","owner":"A","t":"()->Void","pad":"$mark$pad"}\n');
			text.add('{"k":"type","id":"T$i","f":"A.hx","p":[0,10],"kind":"typedef","pack":"","target":"{x:Int,$pad}"}\n');
		}
		text.add('{"k":"end","nodes":$RECORDS,"types":$RECORDS}\n');
		final path: String = written(text.toString());
		gc();
		gc();
		final before: Float = heapUsed();
		final lines: FileLines = FileLines.open(path);
		final read: CompilerFacts = table(lines);
		lines.close();
		gc();
		gc();
		final fromFile: Float = heapUsed() - before;
		final dump: String = sys.io.File.getContent(path);
		gc();
		gc();
		final held: Float = heapUsed();
		final built: CompilerFacts = table(dump);
		gc();
		gc();
		final fromText: Float = heapUsed() - held;
		sys.FileSystem.deleteFile(path);
		Assert.equals(read.configurations.length, built.configurations.length);
		Assert.isTrue(
			fromFile < fromText * MAX_RETAINED,
			'the table holds ${Math.round(fromFile)} bytes read from the file, ${Math.round(fromText)} from the text'
		);
		#else
		Assert.pass();
		#end
	}

	/** A table over the one dump `text`. */
	private static function table(text: DumpText): CompilerFacts {
		return CompilerFacts.build([{ name: 'one', text: text, file: path -> path }], file -> {
			switch file {
				case 'A.hx': SOURCE;
				case 'B.hx': 'class B {}';
				case _: null;
			}
		}, file -> file);
	}

	/** What a table holds, as its queries answer: configurations, targets, types and nodes. */
	private static function facts(t: CompilerFacts): Array<String> {
		final out: Array<String> = ['configurations ${t.configurations.join(',')}', 'targets ${t.targets.join(',')}'];
		final types: Array<String> = [ for (id in t.typeIds()) id ];
		types.sort(Compare.compareString);
		for (id in types) out.push('type $id ${t.type(id)?.kind} ${t.typePosition(id)?.file}');
		final nodes: Array<String> = [ for (id in t.nodeIds()) id ];
		nodes.sort(Compare.compareString);
		for (id in nodes) out.push('node $id ${t.node(id)?.signature} ${t.node(id)?.calls.length} ${t.node(id)?.vars[0]?.at?.file}');
		return out;
	}

	/** A file holding `text`, under this process's scratch name. */
	private static function written(text: String): String {
		final path: String = TempScratch.slot('compiler-facts-file-read', '.jsonl');
		sys.io.File.saveContent(path, text);
		return path;
	}

	/** A facts file of `RECORDS` file records, each naming a path of `PATH` characters. */
	private static function large(): String {
		final pad: String = ''.lpad('x', PATH);
		final text: StringBuf = new StringBuf();
		text.add('{"k":"facts","v":1,"inline":true}\n');
		for (i in 0...RECORDS) text.add('{"k":"file","i":0,"path":"$i$pad"}\n');
		text.add('{"k":"end","nodes":0,"types":0}\n');
		return written(text.toString());
	}

	#if nodejs
	/** The live heap of this process, in bytes. */
	private static function heapUsed(): Float {
		return js.Syntax.code('process.memoryUsage().heapUsed');
	}
	#end

}
