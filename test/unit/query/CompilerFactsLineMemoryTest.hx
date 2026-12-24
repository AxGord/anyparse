package unit.query;

import anyparse.query.CompilerFacts;

using StringTools;

/**
 * A table of `CompilerFacts` holds nothing of the text its dump was read from: a line cut from a string is a view of the
 * whole of it, and a dump holding one character outside Latin-1 is a two-byte string.
 */
@:nullSafety(Strict) class CompilerFactsLineMemoryTest extends Test {

	/** How many node lines the dump holds. */
	private static inline final LINES: Int = 10000;

	/** The padding that sizes each node line. */
	private static inline final PAD: Int = 2000;

	/** The live heap the table may hold per character of its node lines. */
	private static inline final MAX_BYTES_PER_CHAR: Float = 1.5;

	@:pin('control')
	@:killer('M-FACT-LINE-DETACHED')
	public function testATableHoldsNothingOfTheDumpItsNodeLinesWereCutFrom(): Void {
		#if nodejs
		final gc: () -> Void = js.Syntax.code("(require('v8').setFlagsFromString('--expose-gc'), require('vm').runInNewContext('gc'))");
		gc();
		gc();
		final before: Float = heapUsed();
		final chars: Array<Int> = [0];
		final facts: CompilerFacts = table(chars);
		gc();
		gc();
		final grown: Float = heapUsed() - before;
		Assert.equals(1, facts.configurations.length);
		Assert.isTrue(
			grown < chars[0] * MAX_BYTES_PER_CHAR, 'the table holds ${Math.round(grown)} bytes for ${chars[0]} characters of node lines'
		);
		#else
		Assert.pass();
		#end
	}

	/** A table over one dump of `LINES` node lines, one of them holding a character outside Latin-1; `chars[0]` counts their characters. */
	private static function table(chars: Array<Int>): CompilerFacts {
		final pad: String = ''.lpad('x', PAD);
		final text: StringBuf = new StringBuf();
		text.add('{"k":"facts","v":1,"inline":true}\n');
		for (i in 0...LINES) {
			final mark: String = i == 0 ? '—' : 'x';
			final line: String = '{"k":"node","id":"A.f$i","f":"A.hx","p":[${i * 10},${i * 10 + 5}],"kind":"method","owner":"A",'
				+ '"t":"()->Void","pad":"$mark$pad"}';
			chars[0] += line.length;
			text.add(line);
			text.add('\n');
		}
		text.add('{"k":"end","nodes":$LINES,"types":0}\n');
		return CompilerFacts.build([{ name: 'one', text: text.toString(), file: path -> path }], file -> null, file -> file);
	}

	#if nodejs
	/** The live heap of this process, in bytes. */
	private static function heapUsed(): Float {
		return js.Syntax.code('process.memoryUsage().heapUsed');
	}
	#end

}
