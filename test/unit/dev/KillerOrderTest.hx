package unit.dev;

import dev.KillerOrder;
import dev.ShardPlan;

/** The order a generated mutant's killer-first run takes its fixtures in, and which of them stand before its first red one. */
@:nullSafety(Strict) final class KillerOrderTest extends Test {

	private static final KILLERS: String =
		'p.NewTest.testA,p.SlowTest.testB,p.SlowTest.testA,p.WideTest.testA,p.WideTest.testB,p.FastTest.testA';

	/** `p.WideTest` is cheaper a test than `p.SlowTest`, and `p.NewTest` was never timed. */
	private static final TIMES: String = '10\t1\tp.FastTest\n900\t3\tp.SlowTest\n4000\t40\tp.WideTest\n';

	/** The cost of a class is what its named tests take; the tests of a class keep the order they are named in. */
	@:pin('control')
	@:killer('M-KILLER-ORDER-CLASS-TOTAL', 'M-KILLER-ORDER-UNKNOWN-FIRST')
	public function testTheCheapestClassGoesFirstAndAnUnknownOneLast(): Void {
		Assert.same([
			'p.FastTest.testA',
			'p.WideTest.testA',
			'p.WideTest.testB',
			'p.SlowTest.testB',
			'p.SlowTest.testA',
			'p.NewTest.testA'
		], ordered('', []));
	}

	/** Past every cost and every hint: a class red without a mutant stands behind the ones that can end a run. */
	@:pin('control')
	@:killer('M-KILLER-ORDER-RED-NOT-LAST')
	public function testAClassRedWithoutAMutantGoesLast(): Void {
		final order: Array<String> = ordered('p.FastTest.testA', ['p.FastTest']);
		Assert.equals('p.WideTest.testA', order[0]);
		Assert.equals('p.FastTest.testA', order[order.length - 1]);
	}

	@:pin('control')
	@:killer('M-KILLER-ORDER-THROUGH-WHOLE')
	public function testWhatRanBeforeTheRedClassEndedIsThePrefixThroughIt(): Void {
		final order: Array<String> = ordered('', []);
		Assert.same(order.slice(0, 3), KillerOrder.through(order, 'p.WideTest.testA'));
		Assert.same(order, KillerOrder.through(order, 'p.OtherTest.testA'), 'a class the run does not name bounds nothing');
	}

	public function testABlankBetweenCommasIsNoFixture(): Void {
		Assert.same(['p.FastTest.testA'], KillerOrder.of(' p.FastTest.testA, ,', { times: [], first: '', last: [] }));
	}

	private static function ordered(first: String, last: Array<String>): Array<String> {
		return KillerOrder.of(KILLERS, { times: ShardPlan.parseWeights(TIMES), first: first, last: last });
	}

}
