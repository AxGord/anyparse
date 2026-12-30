package unit.query;

import anyparse.query.CompilerFacts.CallFact;
import anyparse.query.CompilerFacts.FactNode;
import anyparse.query.CompilerFacts.FactPos;
import anyparse.query.FactNodeRecords;
import anyparse.query.FactText;
import anyparse.runtime.Span;

/** Which calls a node records give the expression at their range a type. */
class FactTextTypedSitesTest extends Test {

	/** The compiler's own append of a comprehension's body sits at the body, on a receiver at the whole comprehension. */
	@:pin('control')
	@:killer('M-FACTTEXT-ENCLOSING-RECEIVER')
	public function testACallInsideItsReceiverTypesNothing(): Void {
		Assert.equals(0, sitesOf(at('A.hx', 0, 30)));
		Assert.equals(0, sitesOf(at('A.hx', 10, 25)));
	}

	/** A receiver that does not hold its call, ends with it or stands in another file is no such append: both count. */
	@:pin('control')
	@:killer('M-FACTTEXT-RECEIVER-ANY')
	public function testACallBesideItsReceiverTypesBoth(): Void {
		Assert.equals(2, sitesOf(at('A.hx', 10, 12)));
		Assert.equals(2, sitesOf(at('A.hx', 10, 20)));
		Assert.equals(2, sitesOf(at('A.hx', 25, 30)));
		Assert.equals(2, sitesOf(at('B.hx', 0, 30)));
	}

	/** How many typed positions a call at 10–20 of `A.hx` on a receiver at `receiver` gives. */
	private static function sitesOf(receiver: FactPos): Int {
		final node: FactNode = FactNodeRecords.emptyNode('C.f', {
			id: 'C.f',
			kind: 'method',
			owner: 'C',
			t: '()->Void',
			f: 'A.hx',
			p: [0, 40]
		}, at('A.hx', 0, 40));
		final call: CallFact = {
			target: 'Array.push',
			access: 'FInstance',
			receiver: 'Array<Int>',
			receiverAt: receiver,
			result: 'Int',
			at: at('A.hx', 10, 20),
			signature: null,
			site: null,
			body: null,
			operand: null,
			operandExact: false
		};
		node.calls.push(call);
		return FactText.typedSites(node, false).length;
	}

	private static function at(file: String, from: Int, to: Int): FactPos {
		return { file: file, span: new Span(from, to) };
	}

}
