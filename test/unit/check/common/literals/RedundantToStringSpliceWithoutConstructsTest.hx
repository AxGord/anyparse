package unit.check.common.literals;

import anyparse.check.common.literals.RedundantToString;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The shorthand splice the collapse of an interpolated `.toString()` writes is asked of the grammar's `Constructs`; a grammar
 * that builds no splice keeps the braces and drops only the call.
 */
@:nullSafety(Strict) class RedundantToStringSpliceWithoutConstructsTest extends Test {

	private static final DOLLAR: String = String.fromCharCode(36);

	private static final SOURCE: String = 'class K { public function toString():String return \'k\'; } @:nullSafety(Strict) class C {'
		+ ' function f(x:K) { final s:String = \'$DOLLAR{x.toString()}\'; } }';

	/** Under the real grammar the call and its braces go; under a grammar that builds no splice, only the call. */
	@:pin('control')
	@:killer('M-RTS-SPLICE-UNBUILT')
	public function testACollapsedInterpolationKeepsItsBracesWhereTheGrammarBuildsNoSplice(): Void {
		final check: RedundantToString = new RedundantToString();
		Assert.isTrue(CheckFixture.fixedSource(check, SOURCE).indexOf('\'${DOLLAR}x\'') != -1, 'the shorthand under the real grammar');
		final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutReferences);
		Assert.isTrue(CheckFixture.fixedSource(check, SOURCE, refusing).indexOf('\'$DOLLAR{x}\'') != -1, 'the braces under a refusing one');
	}

}
