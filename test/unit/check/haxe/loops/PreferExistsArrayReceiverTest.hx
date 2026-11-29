package unit.check.haxe.loops;

import anyparse.check.haxe.loops.PreferExists;

/**
 * A member-access receiver that is already a primary expression carries no parentheses: the
 * `prefer-exists` fold of an array-literal iterable splices it bare, and a looser one keeps its pair.
 * The `redundant-parens` receiver slot is held by `RedundantParensCheckTest`.
 */
class PreferExistsArrayReceiverTest extends Test {

	/** The extension spelling the fold writes brings its `using` along. */
	private static final USING: String = 'using Lambda;\n\n';

	@:pin('control')
	@:killer('M-LAMBDA-POSTFIX-ALWAYS-WRAPPED')
	public function testFoldSplicesAnArrayLiteralReceiverBare(): Void {
		final src: String = wrap('for (s in [1, 2]) if (s > 1) return true;\n\t\treturn false;');
		Assert.equals(USING + wrap('return [1, 2].exists(s -> s > 1);'), CheckFixture.fixedSource(new PreferExists(), src));
	}

	@:pin('control')
	@:killer('M-LAMBDA-POSTFIX-NEVER-WRAPPED')
	public function testFoldKeepsParensAroundALooseReceiver(): Void {
		final src: String = wrap('for (s in a ?? []) if (s > 1) return true;\n\t\treturn false;');
		Assert.equals(USING + wrap('return (a ?? []).exists(s -> s > 1);'), CheckFixture.fixedSource(new PreferExists(), src));
	}

	private static function wrap(body: String): String {
		return 'class C {\n\tfunction f(a:Array<Int>, b:Array<Int>):Bool {\n\t\t$body\n\t}\n}';
	}

}
