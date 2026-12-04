package unit.util;

using anyparse.util.Arrays;

/** `Arrays.distinct` / `distinctBy`: the first sighting of each value or key stays, in iteration order. */
final class ArraysTest extends Test {

	@:pin('control')
	@:killer('M-UTIL-DISTINCT-STRING-SEEN')
	public function testARepeatedStringKeepsItsFirstPlace(): Void {
		final xs: Array<String> = ['b', 'a', 'b', 'c', 'a'];
		Assert.same(['b', 'a', 'c'], xs.distinct());
	}

	@:pin('control')
	@:killer('M-UTIL-DISTINCT-INT-SEEN')
	public function testARepeatedIntKeepsItsFirstPlace(): Void {
		final xs: Array<Int> = [3, 1, 3, 2, 1, 2];
		Assert.same([3, 1, 2], xs.distinct());
	}

	@:pin('control')
	@:killer('M-UTIL-DISTINCT-OTHER-SEEN')
	public function testAReferenceRepeatedIsKeptOnce(): Void {
		final a: { n: Int } = { n: 1 };
		final b: { n: Int } = { n: 1 };
		final xs: Array<{ n: Int }> = [a, b, a];
		final out: Array<{ n: Int }> = xs.distinct();
		Assert.equals(2, out.length);
		Assert.isTrue(out[0] == a && out[1] == b);
	}

	@:pin('control')
	@:killer('M-UTIL-DISTINCT-KEEPS-REPEATS')
	public function testDistinctByKeepsTheFirstElementOfEachKey(): Void {
		final words: Array<String> = ['ant', 'bee', 'ape', 'bug', 'cat'];
		Assert.same(['ant', 'bee', 'cat'], words.distinctBy(w -> w.charAt(0)));
	}

	@:pin('control')
	@:killer('M-UTIL-DISTINCT-INT-SEEN')
	public function testAStringKeyOrAnIntKeyKeepsItsFirstElement(): Void {
		final keys: Array<String> = ['1', 'x', '1'];
		Assert.same(['1', 'x'], keys.distinctBy(k -> k));
		final lengths: Array<String> = ['ab', 'c', 'de', 'f'];
		Assert.same(['ab', 'c'], lengths.distinctBy(w -> w.length));
	}

}
