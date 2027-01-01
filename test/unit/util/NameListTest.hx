package unit.util;

import anyparse.util.NameList;

/** `NameList.firstFew`: a list past the limit names its first entries and counts the rest, a shorter one is named whole. */
final class NameListTest extends Test {

	@:pin('control')
	@:killer('M-UTIL-NAME-LIST-MORE-UNSAID')
	public function testAListPastTheLimitCountsTheRest(): Void {
		Assert.equals('a, b (+3 more)', NameList.firstFew(['a', 'b', 'c', 'd', 'e'], 2));
	}

	@:pin('control')
	@:killer('M-UTIL-NAME-LIST-NONE-LEFT-SAID')
	public function testAListAtTheLimitIsNamedWhole(): Void {
		Assert.equals('a, b', NameList.firstFew(['a', 'b'], 2));
		Assert.equals('a', NameList.firstFew(['a'], 2));
	}

}
