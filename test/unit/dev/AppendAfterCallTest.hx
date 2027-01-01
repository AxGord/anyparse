package unit.dev;

/**
 * An append to a local after a call reads the local after the call, in the codegen the suite is built with: a write a
 * closure makes to the local inside that call is kept. The compiler's fusion of user variables reads the local first and
 * loses the write on js (HaxeFoundation/haxe#13293), so the build files turn that fusion off.
 */
@:nullSafety(Strict) final class AppendAfterCallTest extends Test {

	@:pin('guard')
	public function testAStringAppendKeepsWhatTheClosureWrote(): Void {
		var printed: String = '';
		final warned: String = after(() -> printed = 'a', 'b');
		printed += warned;
		Assert.equals('ab', printed);
	}

	@:pin('guard')
	public function testASumWrittenOutKeepsWhatTheClosureWrote(): Void {
		var total: Int = 0;
		final added: Int = after(() -> total = 1, 10);
		total = total + added;
		Assert.equals(11, total);
	}

	@:pin('guard')
	public function testADifferenceKeepsWhatTheClosureWrote(): Void {
		var left: Int = 0;
		final taken: Int = after(() -> left = 10, 1);
		left -= taken;
		Assert.equals(9, left);
	}

	/** The optimizer splits a structure that never leaves its function into one local per field, so a field is such a local too. */
	@:pin('guard')
	public function testAFieldOfALocalStructureKeepsWhatTheClosureWrote(): Void {
		final tally: { count: Int } = { count: 0 };
		final added: Int = after(() -> tally.count = 1, 10);
		tally.count += added;
		Assert.equals(11, tally.count);
	}

	/** `value`, once `act` has run. */
	private static function after<T>(act: () -> Void, value: T): T {
		act();
		return value;
	}

}
