package unit.query;

import anyparse.query.ParsedRootMemo;
import anyparse.query.RootProjection;

/** `ParsedRootMemo` parses a source once while its root is held, and remembers a source that does not parse. */
@:nullSafety(Strict) final class ParsedRootMemoTest extends Test {

	/** A held root, and the null of a source that does not parse, are answered with no second parse. */
	@:pin('control')
	@:killer('M-ROOTS-HELD-PARSED-AGAIN')
	public function testAHeldSourceIsParsedOnce(): Void {
		final memo: ParsedRootMemo<String> = spent();
		Assert.equals(2, memo.parses);
		Assert.equals('A', take(memo, 'a'));
		Assert.isNull(take(memo, 'broken'));
		Assert.equals(2, memo.parses);
	}

	/** `held` answers what is there and parses nothing. */
	public function testHeldParsesNothing(): Void {
		final memo: ParsedRootMemo<String> = spent();
		Assert.equals('A', memo.held('a'));
		Assert.isNull(memo.held('other'));
		Assert.equals(2, memo.parses);
	}

	/** `forget` drops one source, whatever its parse gave, and the projections taken of it. */
	public function testForgetDropsOneSource(): Void {
		final memo: ParsedRootMemo<String> = spent();
		for (source in ['a', 'broken']) memo.forget(source);
		Assert.equals('A', take(memo, 'a'));
		Assert.isNull(take(memo, 'broken'));
		Assert.equals(4, memo.parses);
		memo.release();
		Assert.equals('A', memo.held('a'), 'one projection was taken since, so the root has others to give');
	}

	/** `retain` drops each source that is not live, a failure included, and keeps the rest. */
	@:pin('control')
	@:killer('M-ROOTS-RETAIN-KEEPS-STALE')
	public function testRetainDropsWhatIsNotLive(): Void {
		final memo: ParsedRootMemo<String> = spent();
		memo.retain(['a' => true]);
		Assert.equals('A', take(memo, 'a'));
		Assert.isNull(take(memo, 'broken'));
		Assert.equals(3, memo.parses);
	}

	/** `release` drops a root each projection was taken of, and keeps one with a projection to give and every failure. */
	@:pin('control')
	@:killer('M-ROOTS-RELEASE-FORGETS-FAILURES', 'M-ROOTS-RELEASED-UNSPENT')
	public function testReleaseDropsOnlySpentRoots(): Void {
		final memo: ParsedRootMemo<String> = spent();
		Assert.equals('B', take(memo, 'b'));
		memo.release();
		Assert.isNull(memo.held('a'));
		Assert.equals('B', memo.held('b'));
		Assert.isNull(take(memo, 'broken'));
		Assert.equals(3, memo.parses);
	}

	/** A memo every projection was taken from of a source that parses, `a`, and of one that does not, `broken`. */
	private static function spent(): ParsedRootMemo<String> {
		final memo: ParsedRootMemo<String> = new ParsedRootMemo();
		for (projection in RootProjection.createAll()) {
			Assert.equals('A', take(memo, 'a', projection));
			Assert.isNull(take(memo, 'broken', projection));
		}
		return memo;
	}

	private static function take(memo: ParsedRootMemo<String>, source: String, projection: RootProjection = Tree): Null<String> {
		return memo.of(source, projection, text -> text == 'broken' ? null : text.toUpperCase());
	}

}
