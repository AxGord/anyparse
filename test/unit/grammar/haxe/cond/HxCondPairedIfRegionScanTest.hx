package unit.grammar.haxe.cond;

import anyparse.grammar.haxe.cond.HxCondPairedIfRegionScan;

/**
 * `HxCondPairedIfRegionScan`, the reader generated from the declared region text `HxCondPairedIfRegion`, read directly: a
 * region is read through its `#end` only when no branch of it leaves an `if` without its `else`.
 */
@:nullSafety(Strict) final class HxCondPairedIfRegionScanTest extends utest.Test {

	@:pin('control')
	@:killer('M-PAIRED-IF-NO-PAIR')
	public function testAnIfWithItsElseIsPaired(): Void {
		assertPaired('q if (c) g(); else #end');
		assertPaired('q if (c) g(); else if (d) k(); else #end');
		assertPaired('q if (c) if (d) g(); else k(); else #end');
		assertPaired('q if (c) g(); else #elseif (r && !s) if (d) k(); else #else if (e) h(); else #end');
	}

	@:pin('control')
	@:killer('M-PAIRED-IF-LONE-IF')
	public function testAnIfWithoutElseIsNotPaired(): Void {
		assertOpen('q if (c) #end');
		assertOpen('q if (c) { #else { #end');
		assertOpen('q if (c) if (d) g(); else #end');
		assertOpen('q if (c) g(); else if (d) #end');
	}

	/** One open branch is enough, whichever it is. */
	@:pin('control')
	@:killer('M-PAIRED-IF-LONE-IF')
	public function testEveryBranchIsRead(): Void {
		assertOpen('q g(); #else if (c) #end');
		assertOpen('q g(); #elseif r if (c) #else k(); #end');
		assertOpen('q if (c) #else k(); #end');
	}

	/** A word that only contains one of the two is another word. */
	@:pin('guard')
	public function testAWordThatHoldsIfIsNoIf(): Void {
		assertPaired('q g(ifs, _if, elseIf); elsewhere(); #end');
	}

	@:pin('guard')
	public function testAnIfInTextIsNoIf(): Void {
		assertPaired('q @:note(\'if\') #end');
		assertPaired('q @:if g("if"); /* if */ ~/if (/; // if\n #end');
		assertOpen('q if (c) /* else */ g("else"); #end');
	}

	/** An `if` in a pair of brackets ends with the closing one. */
	@:pin('control')
	@:killer('M-PAIRED-IF-NO-GROUP')
	public function testAnIfInBracketsIsClosed(): Void {
		assertPaired('q if (c) { if (d) g(); } else #end');
		assertPaired('q if (c) g([for (i in a) if (i) i]); else #end');
		assertPaired('q g(function() if (d) k()); #end');
	}

	@:pin('control')
	@:killer('M-GROUP-NO-NESTED-REGION')
	public function testARegionInBracketsIsReadOver(): Void {
		assertPaired('q if (c) { #if r if (d) g(); #elseif s k(); #else h(); #end } else #end');
	}

	/** With `z` set, the brace closes the first `if` and the next one stands outside it. */
	@:pin('control')
	@:killer('M-GROUP-REGION-SPLITS-BRACKETS')
	public function testABracketPairARegionSplitsIsNoPair(): Void {
		assertOpen('q { x(); #if z } else #end if (b) #if z { #end y(); } #end');
	}

	/** A bracket may open or close a pair whose other side stands outside the region. */
	@:pin('control')
	@:killer('M-PAIRED-IF-NO-BRACKET')
	public function testABracketWithoutPartnerIsReadOver(): Void {
		assertPaired('q for (i in a) { #else while (b) { #end');
		assertPaired('q } catch (e) { #end');
		assertPaired('q if (c) g(); else { #end');
	}

	/** The `if` of a lone `else` stands in front of the region; one the `else` brings along may still be open. */
	@:pin('control')
	@:killer('M-PAIRED-IF-NO-LONE-ELSE')
	public function testALoneElseIsReadOver(): Void {
		assertPaired('q } else { #end');
		assertOpen('q } else if (c) { #end');
	}

	/** A nested region pairs nothing with the text around it, since a configuration may leave it out. */
	@:pin('control')
	@:killer('M-PAIRED-IF-NO-NESTED-REGION')
	public function testANestedRegionIsReadOnItsOwn(): Void {
		assertPaired('q if (c) #if r g(); #else k(); #end else #end');
		assertPaired('q #if r if (c) g(); else #end #end');
		assertOpen('q if (c) g(); #if r else #end #end');
		assertOpen('q #if r if (c) #end g(); #end');
	}

	/** What the declared pieces do not read leaves the region undecided. */
	@:pin('guard')
	public function testTextThatDoesNotEndIsNotPaired(): Void {
		assertOpen('q g("); #end');
		assertOpen('q g(); /* #end');
		assertOpen('q g();');
	}

	private function assertPaired(text: String): Void {
		Assert.equals(text.length, end('$text h();'), text);
	}

	private function assertOpen(text: String): Void {
		Assert.equals(0, end('$text h();'), text);
	}

	/** Where the reader leaves the text behind the region's `#if`. */
	private static function end(text: String): Int {
		return HxCondPairedIfRegionScan.endAt(new StringInput(text), 0);
	}

}
