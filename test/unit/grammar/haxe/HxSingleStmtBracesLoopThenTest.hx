package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;

/**
 * Gate 8 of `SingleStmtBraces.unwrapStmt` for a loop: under `singleStatementBraces: "remove"` a bare `for` / `while`
 * in then-position before an `else` keeps or gains braces only where its tail would capture that `else` on reparse -
 * and the `else` gains its own by gate 7. `bracesConfig.loopBeforeElseBraces` asks for the cautious form: every such
 * loop. A loop with no `else` after it still de-braces, and the `symmetric` policy, which never removes braces, is
 * left alone.
 */
@:nullSafety(Strict) final class HxSingleStmtBracesLoopThenTest extends HxTestHelpers {

	private static final forceBuildParser: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;
	private static final forceBuildWriter: Class<HaxeModuleTriviaWriter> = HaxeModuleTriviaWriter;
	private static final removeConfig: String = '{ "whitespace": { "bracesConfig": { "singleStatementBraces": "remove" } } }';

	private static final guardConfig: String =
		'{ "whitespace": { "bracesConfig": { "singleStatementBraces": "remove", "loopBeforeElseBraces": true } } }';

	private static final guardOnlyConfig: String = '{ "whitespace": { "bracesConfig": { "loopBeforeElseBraces": true } } }';

	private static final symmetricConfig: String =
		'{ "whitespace": { "bracesConfig": { "singleStatementBraces": "symmetric", "loopBeforeElseBraces": true } } }';

	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-OFF')
	public function testBareForThenBeforeElseGainsBraces(): Void {
		assertWrites(
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n\t\telse\n\t\t\th();\n'
			+ '\t}\n}',
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n\t\t} else {\n'
			+ '\t\t\th();\n\t\t}\n\t}\n}',
			guardConfig
		);
	}

	/** A `while` in the then-position of an `else if` link braces the whole chain, as any brace-keeping link does. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-OFF')
	public function testBareWhileInAnElseIfLinkBracesTheChain(): Void {
		assertWrites(
			'class C {\n\tfunction f(a:Bool, b:Bool) {\n\t\tif (a)\n\t\t\tg();\n\t\telse if (b)\n\t\t\twhile (b)\n\t\t\t\tg();\n'
			+ '\t\telse\n\t\t\th();\n\t}\n}',
			'class C {\n\tfunction f(a:Bool, b:Bool) {\n\t\tif (a) {\n\t\t\tg();\n\t\t} else if (b) {\n\t\t\twhile (b)\n\t\t\t\tg();\n'
			+ '\t\t} else {\n\t\t\th();\n\t\t}\n\t}\n}',
			guardConfig
		);
	}

	/** The keep direction: a braced loop before an `else` is not de-braced, so `fmt` does not undo its own repair. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-KEEP-OFF')
	public function testBracedLoopThenBeforeElseKeepsBraces(): Void {
		final source: String = 'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\t} else {\n\t\t\th();\n\t\t}\n\t}\n}';
		assertWrites(source, source, guardConfig);
	}

	/** With no `else` after it nothing can seem to bind to the loop, so it de-braces as before. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-WITHOUT-ELSE')
	public function testLoopThenWithoutElseStillDeBraces(): Void {
		assertWrites(
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n\t\t}\n\t}\n}',
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n\t}\n}', guardConfig
		);
	}

	/** `symmetric` repairs only an asymmetry, and two bare branches are symmetric: the gate belongs to `remove`. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-SYMMETRIC')
	public function testSymmetricPolicyLeavesABareLoopThen(): Void {
		final source: String = 'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\telse\n\t\t\th();\n\t}\n}';
		assertWrites(source, source, symmetricConfig);
	}

	/**
	 * A loop whose last statement the `else` closes (`for (x in xs) g(x) else`) gets that `;` inside the braces gate 8
	 * builds, and so does an `if` / `else` there: `{ for (x in xs) g(x) }` does not compile.
	 */
	@:pin('control')
	@:killer('M-SSB-WRAP-SPINE-TERMINATOR')
	public function testWrappedThenWritesTheTerminatorTheElseClosed(): Void {
		assertWrites(
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) for (x in xs) g(x) else h();\n\t}\n}',
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n\t\t} else {\n'
			+ '\t\t\th();\n\t\t}\n\t}\n}',
			guardConfig
		);
		assertWrites(
			'class C {\n\tfunction f(a:Bool, b:Bool) {\n\t\tif (a) if (b) g(1) else k() else h();\n\t}\n}',
			'class C {\n\tfunction f(a:Bool, b:Bool) {\n\t\tif (a) {\n\t\t\tif (b)\n\t\t\t\tg(1)\n\t\t\telse\n\t\t\t\tk();\n'
			+ '\t\t} else {\n\t\t\th();\n\t\t}\n\t}\n}',
			removeConfig
		);
	}

	/** The bare loop is safe: the `else` cannot bind inside `g(x);`, and the written text reparses with it on the outer `if`. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-GUARD-ALWAYS')
	public function testBareLoopThenBeforeElseStaysBareWithoutTheKey(): Void {
		final forThen: String = 'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\telse\n\t\t\th();\n\t}\n}';
		assertWrites(forThen, forThen, removeConfig);
		assertElseOnOuterIf(forThen, true);
		final bothLoops: String = 'class C {\n\tfunction f(a:Bool, b:Bool) {\n\t\tif (a)\n\t\t\twhile (b)\n\t\t\t\tadd();\n'
			+ '\t\telse\n\t\t\twhile (b)\n\t\t\t\trm();\n\t}\n}';
		assertWrites(bothLoops, bothLoops, removeConfig);
		assertElseOnOuterIf(bothLoops, true);
	}

	/** A braced loop whose tail seals itself de-braces with its `else`, and the bare text keeps the `else` on the outer `if`. */
	@:pin('control')
	@:killer('M-SSB-LOOP-THEN-GUARD-ALWAYS')
	public function testBracedLoopThenBeforeElseDeBracesWhenSafe(): Void {
		final bare: String = 'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\telse\n\t\t\th();\n\t}\n}';
		assertWrites(
			'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\t} else {\n\t\t\th();\n\t\t}\n\t}\n}',
			bare, removeConfig
		);
		assertElseOnOuterIf(bare, true);
	}

	/**
	 * A loop whose tail ends on an `if` with no `else` of its own would capture the outer `else` once bare, so the
	 * braces stay and the written text reparses with that `else` on the outer `if`.
	 */
	@:pin('guard')
	public function testLoopThenWithADanglingTailKeepsBraces(): Void {
		final source: String = 'class C {\n\tfunction f(a:Bool, c:Bool, xs:Array<Int>) {\n\t\tif (a) {\n\t\t\tfor (x in xs)\n'
			+ '\t\t\t\tif (c)\n\t\t\t\t\tg(x);\n\t\t} else {\n\t\t\th();\n\t\t}\n\t}\n}';
		assertWrites(source, source, removeConfig);
		assertElseOnOuterIf(source, false);
	}

	/** The key only widens `remove`: with no policy of its own it removes nothing and braces nothing. */
	@:pin('guard')
	public function testLoopKeyAloneChangesNothing(): Void {
		final source: String = 'class C {\n\tfunction f(a:Bool, xs:Array<Int>) {\n\t\tif (a)\n\t\t\tfor (x in xs)\n\t\t\t\tg(x);\n'
			+ '\t\telse\n\t\t\th();\n\t}\n}';
		assertWrites(source, source, guardOnlyConfig);
	}

	/**
	 * Reparses `written` and asserts the first statement of `f` is an `if` that owns its `else`: its then-branch is a
	 * loop over a plain statement (`bare`) or a block, so the `else` cannot belong to an `if` inside the loop.
	 */
	private function assertElseOnOuterIf(written: String, bare: Bool): Void {
		switch fnBodyStmts(parseSingleFnDecl(written))[0] {
			case IfStmt(outer):
				Assert.notNull(outer.elseBody, 'the else binds to the outer if');
				Assert.isTrue(
					switch outer.thenBody {
						case ForStmt(loop):
							bare && loop.body.match(ExprStmt(_));
						case WhileStmt(loop):
							bare && loop.body.match(ExprStmt(_));
						case BlockStmt(_): !bare;
						case _: false;
					},
					'the then-branch has the expected shape'
				);
			case _:
				Assert.fail('expected an if as the first statement');
		}
	}

	private static function assertWrites(source: String, expected: String, configJson: String): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(configJson);
		final once: String = HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(source), opts);
		Assert.equals('$expected\n', once);
		Assert.equals(once, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(once), opts), 'idempotent');
	}

}
