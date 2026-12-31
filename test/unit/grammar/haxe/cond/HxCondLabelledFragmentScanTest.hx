package unit.grammar.haxe.cond;

import anyparse.grammar.haxe.cond.HxCondLabelledFragmentScan;

/**
 * `HxCondLabelledFragmentScan`, the reader generated from the declared fragment `HxCondLabelledFragment`, read directly:
 * a label is found outside braces only, behind anything that may hold a quote, a brace or a word of its own.
 */
@:nullSafety(Strict) final class HxCondLabelledFragmentScanTest extends utest.Test {

	@:pin('guard')
	public function testALabelOutsideBracesIsFoundUpToItsWord(): Void {
		final source: String = " foo k(); case 'a': #end";
		Assert.equals(source.indexOf(' \'a'), end(source));
		assertHeld('(a || b) { k(); } #else default: #end');
	}

	/** Only the two words open a label, and only as whole words. */
	@:pin('guard')
	public function testAFragmentWithoutALabelIsNoMatch(): Void {
		assertNotHeld('foo k(cases, defaultValue, lowercase); #end');
		assertNotHeld('foo if (x) switch b { case 1: q(); default: } else #end');
	}

	/** An unclosed brace leaves no telling whose label comes after it. */
	@:pin('guard')
	public function testALabelAfterAnUnclosedBraceIsNoMatch(): Void {
		assertNotHeld('foo if (x) { #end case 1:');
		assertNotHeld('foo } case 1: #end');
	}

	/** The words of a string, a comment and a regex are text. */
	@:pin('guard')
	public function testALabelInTextIsNoMatch(): Void {
		assertNotHeld('foo k("case 1:"); #end');
		assertNotHeld("foo k('case 1:'); #end");
		assertNotHeld('foo k(); /* case 1: */ #end');
		assertNotHeld('foo k(); // case 1:\n #end');
	}

	/** A quote of the interpolated block does not close the string around it, and an escaped dollar opens no block. */
	@:pin('control')
	@:killer('M-FRAGMENT-NO-INTERPOLATION')
	public function testAnInterpolatedStringIsOneString(): Void {
		assertHeld("foo k('a ${f('{')} b'); case 1: #end");
		assertHeld("foo k('$${ $x'); case 1: #end");
	}

	/** A quote in a line comment opens nothing. */
	@:pin('control')
	@:killer('M-FRAGMENT-NO-LINE-COMMENT')
	public function testAQuoteInALineCommentOpensNothing(): Void {
		assertHeld("foo k(); // don't\n case 1: #end");
	}

	/** A quote in a regex opens nothing. */
	@:pin('control')
	@:killer('M-FRAGMENT-NO-REGEX')
	public function testAQuoteInARegexOpensNothing(): Void {
		assertHeld('foo k(~/["{]/g); case 1: #end');
	}

	/** A metadata tag may be named by a label's word, alone or in its path. */
	@:pin('control')
	@:killer('M-FRAGMENT-NO-META')
	public function testAMetadataTagIsNoLabel(): Void {
		assertNotHeld('foo @:default #end');
		assertNotHeld('foo @:a.default #end');
		assertHeld('foo @:keep k(); case 1: #end');
	}

	private function assertHeld(source: String): Void {
		Assert.isTrue(end(source) > 0, source);
	}

	private function assertNotHeld(source: String): Void {
		Assert.equals(0, end(source), source);
	}

	private static function end(source: String): Int {
		return HxCondLabelledFragmentScan.endAt(new StringInput(source), 0);
	}

}
