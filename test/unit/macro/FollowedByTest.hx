package unit.macro;

import unit.macro.FollowedByParser.FollowedBySpanParser;
import unit.macro.spans.Pairs.FollowedByWrapS;

/** `@:followedBy` takes a `@:lit` or `@:kw` branch only when a listed token follows, consuming nothing. */
class FollowedByTest extends Test {

	@:pin('control')
	@:killer('M-FOLLOWED-BY-FIRST-TOKEN-ONLY')
	public function testWildcardTakenBeforeEachFollower(): Void {
		assertWildcard('_ :', Colon);
		assertWildcard('_ ,', Comma);
		assertWildcard('_ if', If);
	}

	@:pin('control')
	@:killer('M-FOLLOWED-BY-IGNORED')
	public function testWildcardFallsThroughBeforeAnotherToken(): Void {
		final wrap: FollowedByWrap = FollowedByParser.parse('_ =');
		assertNamed('_', wrap.head);
		Assert.isTrue(wrap.tail.match(Assign));
	}

	@:pin('control')
	@:killer('M-FOLLOWED-BY-NO-WORD-BOUNDARY')
	public function testKeywordFollowerKeepsItsWordBoundary(): Void {
		final wrap: FollowedByWrap = FollowedByParser.parse('_ iff');
		assertNamed('_', wrap.head);
		assertNamed('iff', wrap.tail);
	}

	@:pin('control')
	@:killer('M-FOLLOWED-BY-KW-BRANCH-UNCHECKED')
	public function testKwBranchTakesTheLookahead(): Void {
		final taken: FollowedByWrap = FollowedByParser.parse('rest :');
		Assert.isTrue(taken.head.match(Rest));
		final passed: FollowedByWrap = FollowedByParser.parse('rest =');
		assertNamed('rest', passed.head);
	}

	public function testFollowerPeekedAfterTrivia(): Void {
		assertWildcard('_ /* c */\n:', Colon);
	}

	@:pin('control')
	@:killer('M-FOLLOWED-BY-CONSUMES')
	public function testLookaheadLeavesThePositionAfterTheHead(): Void {
		final wrap: FollowedByWrapS = FollowedBySpanParser.parse('_ /* c */ :');
		switch wrap.head {
			case Wildcard(span):
				Assert.equals(0, span.from);
				Assert.equals(1, span.to);
			case _:
				Assert.fail('expected the wildcard head');
		}
	}

	private function assertWildcard(source: String, follower: FollowedByType): Void {
		final wrap: FollowedByWrap = FollowedByParser.parse(source);
		Assert.isTrue(wrap.head.match(Wildcard), source);
		Assert.isTrue(Type.enumEq(follower, wrap.tail), source);
	}

	private function assertNamed(expected: String, node: FollowedByType): Void {
		switch node {
			case Named(name):
				Assert.equals(expected, (name: String));
			case _:
				Assert.fail('expected the name `$expected`, got $node');
		}
	}

}
