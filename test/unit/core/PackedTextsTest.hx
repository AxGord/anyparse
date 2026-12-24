package unit.core;

import anyparse.core.PackedTexts;

using StringTools;

/** `PackedTexts` hands back every text it was given, whichever block it lies in and in whatever order it is asked for. */
@:nullSafety(Strict) class PackedTextsTest extends Test {

	/** Enough texts to fill far more blocks than stay read back. */
	private static inline final TEXTS: Int = 3000;

	/** The length a text is padded to at the longest: some are longer than a block. */
	private static inline final LONGEST: Int = 40000;

	@:pin('control')
	@:killer('M-PACKED-TEXTS-WIDE')
	@:killer('M-PACKED-TEXTS-LATIN1')
	@:killer('M-PACKED-TEXTS-SLOT')
	public function testEveryTextReadsBackAsItWasGivenInAnyOrder(): Void {
		final kept: PackedTexts = new PackedTexts();
		final given: Array<String> = [ for (i in 0...TEXTS) textOf(i) ];
		final at: Array<PackedText> = given.map(kept.add);
		final wrong: Array<Int> = [ for (i in 0...TEXTS) if (kept.text(at[i]) != given[i]) i ];
		// far apart in turn, so blocks sharing a slot displace each other
		for (i in 0...TEXTS) {
			final far: Int = (i * 1009) % TEXTS;
			if (kept.text(at[far]) != given[far]) wrong.push(far);
		}
		Assert.same([], wrong);
	}

	@:pin('control')
	@:killer('M-PACKED-TEXTS-SPELLS')
	public function testATextSpellsOnlyItself(): Void {
		final kept: PackedTexts = new PackedTexts();
		final sealed: PackedText = kept.add(''.rpad('ab', LONGEST));
		final open: PackedText = kept.add('open');
		Assert.isTrue(kept.spells(sealed, ''.rpad('ab', LONGEST)));
		Assert.isFalse(kept.spells(sealed, ''.rpad('ba', LONGEST)));
		Assert.isTrue(kept.spells(open, 'open'));
		Assert.isFalse(kept.spells(open, 'shut'));
		Assert.isFalse(kept.spells(open, 'opened'));
	}

	@:pin('control')
	@:killer('M-PACKED-TEXTS-REREAD')
	public function testNeighbouringTextsUnpackTheirBlockOnce(): Void {
		#if nodejs
		final kept: PackedTexts = new PackedTexts();
		final first: PackedText = kept.add('first');
		final second: PackedText = kept.add(''.rpad('ab', LONGEST));
		Assert.equals(
			1, unpackings(() -> for (_ in 0...3) {
				Assert.equals('first', kept.text(first));
				Assert.isTrue(kept.spells(second, ''.rpad('ab', LONGEST)));
			})
		);
		#else
		Assert.pass();
		#end
	}

	public function testATextOfAnotherLengthIsToldApartWithoutUnpacking(): Void {
		#if nodejs
		final kept: PackedTexts = new PackedTexts();
		final at: PackedText = kept.add(''.rpad('ab', LONGEST));
		Assert.equals(0, unpackings(() -> Assert.isFalse(kept.spells(at, 'ab'))));
		#else
		Assert.pass();
		#end
	}

	@:pin('control')
	@:killer('M-PACKED-TEXTS-UNBOUNDED')
	public function testOnlyAFewBlocksStayReadBack(): Void {
		#if nodejs
		// a block each, far more than stay read back: a second pass over them finds none of its blocks left from the first
		final blocks: Int = 64;
		final kept: PackedTexts = new PackedTexts();
		final at: Array<PackedText> = [ for (i in 0...blocks) kept.add(''.rpad('text $i ', LONGEST)) ];
		Assert.equals(2 * blocks, unpackings(() -> for (_ in 0...2) for (text in at) kept.text(text)));
		#else
		Assert.pass();
		#end
	}

	/** The `i`th text: ASCII, with a character above it that fits one byte, with one that does not, empty, or longer than a block. */
	private static function textOf(i: Int): String {
		return switch i % 100 {
			case 0: '';
			case 1: 'wide $i — 😀';
			case 2: ''.rpad('long $i é ', LONGEST);
			case n if (n < 50): 'café Ä $i ${''.rpad('x$i', i % 700)}';
			case _: 'plain $i ${''.rpad('y$i', i % 700)}';
		};
	}

	#if nodejs
	/** How many blocks `run` unpacks. */
	private static function unpackings(run: () -> Void): Int {
		final count: Array<Int> = [0];
		final own: haxe.Constraints.Function = js.Syntax.code("require('zlib').inflateRawSync");
		js.Syntax.code("require('zlib').inflateRawSync = (...args) => ({0}[0]++, {1}(...args))", count, own);
		run();
		js.Syntax.code("require('zlib').inflateRawSync = {0}", own);
		return count[0];
	}
	#end

}
