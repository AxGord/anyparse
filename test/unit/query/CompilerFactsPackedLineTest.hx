package unit.query;

import anyparse.query.CompilerFacts;
import anyparse.query.FactNodeRecords;
import anyparse.query.format.json.FactCallRecord;
import unit.cli.CliFixture;

using anyparse.util.Groups;
using StringTools;

/**
 * `CompilerFacts` keeps its node lines packed until a question reads them, and most are read late or never: what they
 * cost meanwhile, on the heap and outside it, is well under the characters they spell, and a node made from them answers
 * what its lines record.
 */
@:nullSafety(Strict) class CompilerFactsPackedLineTest extends Test {

	#if nodejs
	/** The buffer pool of the newer node versions, in bytes. */
	private static inline final LARGE_POOL: Int = 1 << 16;
	#end

	/** How many node lines each dump holds. */
	private static inline final LINES: Int = 6000;

	/** How many calls each node line records. */
	private static inline final CALLS: Int = 25;

	/** The memory the table may hold per character of its node lines, its ids and ranges included. */
	private static inline final MAX_BYTES_PER_CHAR: Float = 0.5;

	@:pin('control')
	@:killer('M-PACKED-TEXTS-CHUNK-KEPT')
	public function testTheNodeLinesOfATableTakeLessThanHalfAByteACharacter(): Void {
		#if nodejs
		assertPacked();
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-FACTS-TWIN-TEXTS')
	public function testEveryNodeAnswersWhatItsLinesRecord(): Void {
		final facts: CompilerFacts = table([0, 1]);
		// last first, so no node is made in the order its line was kept
		final wrong: Array<String> = [ for (n in 1...LINES + 1) if (!answersItsLines(facts, LINES - n)) 'f${LINES - n}' ];
		Assert.same([], wrong);
		facts.invalidate('A.hx', source());
		Assert.isNull(facts.node('pack.Owner.f7'));
		final compiled: CompilerFacts = facts.asCompiled();
		for (n in 0...LINES) if (!answersItsLines(compiled, n)) wrong.push('f$n as compiled');
		Assert.same([], wrong);
	}

	@:pin('control')
	@:killer('M-FACTS-FOREIGN-LINE-SHARED')
	public function testALineTwoDumpsWroteAlikeIsPlacedByTheFilesOfEach(): Void {
		// the position names a file by its index in its own dump's table: `B.hx` in one, `C.hx` in the other
		final line: String = '{"k":"node","id":"A.f","f":"A.hx","p":[0,9],'
			+ '"kind":"method","owner":"A","t":"()->Void","vars":[{"n":"x","t":"Int","p":[0,6,7]}]}';
		final dumps: Array<FactsDump> = [ for (file in ['B.hx', 'C.hx']) {
			name: file,
			text: [
				'{"k":"facts","v":1,"inline":true}',
				'{"k":"file","i":0,"path":"$file"}',
				line,
				line,
				'{"k":"end","nodes":2,"types":0}'
			].join('\n'),
			file: path -> path
		} ];
		final facts: CompilerFacts = CompilerFacts.build(dumps, file -> source(), file -> file);
		Assert.same(['B.hx', 'C.hx'], facts.node('A.f')?.vars.map(v -> v.at?.file));
		Assert.equals(2, linesKept(facts, 'A.f'), 'a line one dump wrote twice is kept once');
	}

	public function testALineTwoDumpsWroteAlikeIsKeptOnce(): Void {
		final facts: CompilerFacts = table([0, 1]);
		Assert.equals(1, linesKept(facts, 'pack.Owner.f2'));
		Assert.equals(2, linesKept(facts, 'pack.Owner.f3'));
		Assert.same([0, 1], facts.buildsTyping('pack.Owner.f2'));
	}

	/** Nor does a packed block pin the slab of node's buffer pool it was cut from, which newer node versions make larger. */
	@:pin('control')
	@:killer('M-PACKED-TEXTS-POOLED')
	public function testAPackedLineKeepsNoSlabOfALargeBufferPool(): Void {
		#if nodejs
		final size: Int = js.node.Buffer.poolSize;
		CliFixture.always(() -> js.node.Buffer.poolSize = size, () -> {
			js.node.Buffer.poolSize = LARGE_POOL;
			assertPacked();
		});
		#else
		Assert.pass();
		#end
	}

	/** Whether the node `i` of a table over the dumps 0 and 1 answers the facts of its lines, read here without the table. */
	private static function answersItsLines(facts: CompilerFacts, i: Int): Bool {
		final id: String = 'pack.Owner.f$i';
		final node: Null<FactNode> = facts.node(id);
		if (node == null || facts.buildsTyping(id).join(',') != '0,1') return false;
		final calls: Array<String> = [];
		for (dump in 0...2) {
			final recorded: Null<Array<FactCallRecord>> = FactNodeRecords.parseLine(lineOf(i, dump)).calls;
			if (recorded != null) for (call in recorded) calls.pushUnique('${call.t} ${call.rt} ${call.p.join('-')}');
		}
		return node.signature == FactNodeRecords.parseLine(lineOf(i, 0)).t
			&& node.calls.map(c -> '${c.target} ${c.result} ${c.at.span.from}-${c.at.span.to}').join('\n') == calls.join('\n');
	}

	/** A table over the dumps `dumps`, each of `LINES` node lines (`lineOf`). */
	private static function table(dumps: Array<Int>): CompilerFacts {
		return CompilerFacts.build(
			[ for (dump in dumps) { name: 'dump$dump', text: dumpText(dump), file: path -> path } ], file -> source(), file -> file
		);
	}

	/**
	 * The line of the node `i` in the dump `dump`: the same in every dump for an even `i`, of other calls for an odd one, and
	 * now and then of a signature outside ASCII or outside Latin-1.
	 */
	private static function lineOf(i: Int, dump: Int): String {
		final other: Int = i % 2 * dump;
		final signature: String = switch i % 40 {
			case 0: '(naïve:Ä)->Void';
			case 1: '(wide:—)->Void';
			case _: '()->Void';
		};
		final calls: Array<String> = [ for (c in 0...CALLS) {
			final from: Int = i + c + other;
			final type: String = 'pack.Type${(i * c + other) % 97}';
			final at: String = '"rp":[$from,${from + 3}],"rt":"Null<String>","p":[$from,${from + 9}]';
			'{"t":"$type.member${from % 31}","a":"FInstance","r":"$type",$at}';
		} ];
		return '{"k":"node","id":"pack.Owner.f$i","f":"A.hx","p":[$i,${i + CALLS + 9}],"kind":"method",'
			+ '"owner":"pack.Owner","t":"$signature","calls":[${calls.join(',')}]}';
	}

	/** The text every position of the dumps lies in. */
	private static function source(): String {
		return 'class Owner {'.rpad(' ', LINES * 2);
	}

	/** The facts file of the dump `dump`: `LINES` node lines. */
	private static function dumpText(dump: Int): String {
		final lines: Array<String> = [ for (i in 0...LINES) lineOf(i, dump) ];
		return ['{"k":"facts","v":1,"inline":true}'].concat(lines).concat(['{"k":"end","nodes":$LINES,"types":0}', '']).join('\n');
	}

	/** How many lines the table `facts` keeps for the node `id`. */
	@:access(anyparse.query.CompilerFacts)
	private static function linesKept(facts: CompilerFacts, id: String): Int {
		return facts._nodeLines[id]?.length ?? 0;
	}

	#if nodejs
	/** The memory this process holds, on the live heap and in the buffers outside it, in bytes. */
	private static function held(): Float {
		return js.Syntax.code('process.memoryUsage().heapUsed + process.memoryUsage().external');
	}

	/** Assert that a table grows this process by less than `MAX_BYTES_PER_CHAR` for each character of its node lines. */
	private static function assertPacked(): Void {
		final gc: () -> Void = js.Syntax.code("(require('v8').setFlagsFromString('--expose-gc'), require('vm').runInNewContext('gc'))");
		gc();
		gc();
		final before: Float = held();
		final facts: CompilerFacts = table([0]);
		gc();
		gc();
		final grown: Float = held() - before;
		var chars: Int = 0;
		for (i in 0...LINES) chars += lineOf(i, 0).length;
		Assert.equals(CALLS, facts.node('pack.Owner.f7')?.calls.length);
		Assert.isTrue(grown < chars * MAX_BYTES_PER_CHAR, 'the table holds ${Math.round(grown)} bytes for $chars characters of node lines');
	}
	#end

}
