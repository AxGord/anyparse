package unit.grammar.haxe.lit;

import anyparse.grammar.haxe.lit.HxIntLit;
import utest.Assert;
import utest.Test;

/** `HxIntLit.toInt`: the literal's value, its digit separators dropped. */
class HxIntLitTest extends Test {

	public function testTheValueDropsDigitSeparators(): Void {
		final plain: HxIntLit = '7';
		final grouped: HxIntLit = '1_000';
		Assert.equals(7, plain.toInt());
		Assert.equals(1000, grouped.toInt());
	}

}
