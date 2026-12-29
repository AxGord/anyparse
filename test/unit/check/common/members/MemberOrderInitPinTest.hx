package unit.check.common.members;

import anyparse.check.common.members.MemberOrder;
import anyparse.query.CanonicalEdit;

/** What a dependent or side-effecting initializer does to the finding and to the reorder of the type that holds it. */
class MemberOrderInitPinTest extends Test {

	private static final UNMODELLED: String =
		'#if js\n\tprivate var x: Int;\n\t#if debug\n\tprivate var y: Int;\n\t#end\n\t#else\n\tprivate var z: Int;\n\t#end';

	/** The order that respects the initializer would split the block, so the reorder is refused, not made against it. */
	public function testABlockTheInitializerWouldSplitKeepsTheTypeAsItIs(): Void {
		final src: String = typeOf([
			'#if js\n\tpublic static var b1: Int = 1;\n\n\tprivate static var b2: Int = 2;\n\t#end',
			'public static var p: Int = b1;'
		]);
		final found: Array<Violation> = CheckFixture.violations(new MemberOrder(), src);
		Assert.equals(1, found.length);
		Assert.equals(src, fixedOf(src, found));
		Assert.isTrue((found[0].declineReason ?? '').indexOf('reads a sibling field') >= 0, found[0].declineReason);
	}

	/** Nothing is out of order here, so the dependency pins nothing and the missing blank line is fixed without an excuse. */
	public function testASpacingFindingOfAnOrderedTypeIsNotDeclined(): Void {
		final src: String =
			'class C {\n\n\tpublic static var a: Int = 1;\n\tpublic static var b: Int = a;\n\tpublic function m(): Void {}\n\n}\n';
		final found: Array<Violation> = CheckFixture.violations(new MemberOrder(), src);
		Assert.equals(1, found.length);
		final fixed: String = fixedOf(src, found);
		Assert.isTrue(fixed.indexOf('= a;\n\n') >= 0, fixed);
		Assert.isNull(found[0].declineReason);
	}

	/** A field held below the one it reads is not asked to pass a farther one: it would have to leave its neighbour behind. */
	public function testAFieldReadingItsNeighbourIsNotAskedToPassAFartherOne(): Void {
		assertInOrder([
			'private static var x: Int = 1;',
			'private static var k: Int = 2;',
			'public static var r: Int = k;'
		]);
	}

	/** A whole-file run names the member at which the order breaks, not one that rightly follows its neighbour. */
	public function testAMemberRightlyBehindItsNeighbourIsNotNamed(): Void {
		assertInOrder([
			'private static var x: Int = 1;',
			'public static var k: Int = x;',
			'public static var r: Int = 3;'
		]);
	}

	/** A finding is told what holds its own member below another, not which member reads it. */
	public function testAPinnedFieldIsToldWhatHoldsItBelow(): Void {
		final src: String = typeOf([
			'private static final X: Int = make();',
			'public static final R: Int = 2;',
			'public static final T: Int = R;',
			'private static function make(): Int { return 1; }'
		]);
		final found: Array<Violation> = CheckFixture.violations(new MemberOrder(), src);
		Assert.equals(1, found.length);
		final fixed: String = fixedOf(src, found);
		Assert.isTrue(fixed.indexOf('X: Int') < fixed.indexOf('R: Int'), fixed);
		Assert.isTrue((found[0].declineReason ?? '').indexOf('side-effecting field initializer') >= 0, found[0].declineReason);
	}

	/** A block pinned to the end of its section stays behind a plain field, also beside an `#else` shape nothing models. */
	public function testAPinnedBlockBesideAnUnmodelledElseIsNotAskedForward(): Void {
		assertInOrder([
			UNMODELLED,
			'private var k: Int;',
			'#if cpp\n\tpublic var a: Int;\n\n\tprivate var b: Int;\n\t#end'
		]);
	}

	/** Beside an `#else` shape nothing models the ranks alone are compared: the order inside one rank is not reported. */
	public function testInsideARankNothingIsNamedBesideAnUnmodelledElse(): Void {
		assertInOrder([
			'public static final A: Int = 1;',
			'public static inline final B: Int = 2;',
			UNMODELLED
		]);
	}

	/** A narrowed run also names a member standing above the one it should follow: it is told what holds it there. */
	public function testAPinnedFieldIsToldWhatHoldsItAbove(): Void {
		final src: String = typeOf([
			'private static final X: Int = make();',
			'public static final A: Int = 2;',
			'public static final B: Int = A;',
			'private static function make(): Int { return 1; }'
		]);
		final found: Array<Violation> = CheckFixture.narrowed(new MemberOrder(), src, ['X: Int']);
		Assert.equals(1, found.length);
		final fixed: String = fixedOf(src, found);
		Assert.isTrue(fixed.indexOf('X: Int') < fixed.indexOf('A: Int'), fixed);
		Assert.isTrue((found[0].declineReason ?? '').indexOf('side-effecting field initializer') >= 0, found[0].declineReason);
	}

	private function assertInOrder(members: Array<String>): Void {
		final src: String = typeOf(members);
		final found: Array<Violation> = CheckFixture.violations(new MemberOrder(), src);
		Assert.same([], [ for (v in found) if (v.message.indexOf('canonical order') >= 0) v.message ], src);
	}

	private function fixedOf(src: String, found: Array<Violation>): String {
		return CanonicalEdit.applyEdits(src, new MemberOrder().fix(src, found, new HaxeQueryPlugin()));
	}

	private function typeOf(members: Array<String>): String {
		return 'class C {\n\n\t${members.join('\n\n\t')}\n\n}\n';
	}

}
