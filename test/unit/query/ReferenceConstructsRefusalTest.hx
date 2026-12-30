package unit.query;

import anyparse.query.GrammarPlugin;
import anyparse.query.MoveMember;
import anyparse.query.MoveSymbol.MoveResult;
import anyparse.query.MoveToHelper;
import anyparse.query.Rename;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using StringTools;

/**
 * The move and rename ops ask the grammar's `Constructs` for every qualifier, string splice, access grant, leading parameter
 * and call frame their reference rewrites write; a grammar that builds one of them not gets a refusal naming it, never text
 * the op spelled itself.
 */
@:nullSafety(Strict) class ReferenceConstructsRefusalTest extends Test {

	private static final CALLER: String = 'package pkg;\n\nclass A {\n\tpublic static function s():Int\n\t\treturn t();\n\n'
		+ '\tpublic static function t():Int\n\t\treturn 1;\n}\n';

	private static final PRIVATE: String =
		'package pkg;\n\nclass A {\n\tstatic var k:Int = 1;\n\n\tpublic static function t():Int\n\t\treturn k + 1;\n}\n';

	private static final DEST: String = 'package pkg;\n\nclass B {}\n';

	private static final READER: String = 'package a;\n\nclass Src {\n\tvar count:Int = 1;\n\n\tpublic function new() {}\n\n'
		+ '\tfunction total(k:Int):Int\n\t\treturn count + k;\n}\n';

	private static final CALLED: String = 'package a;\n\nclass Src {\n\tpublic function new() {}\n\n\tpublic function go():Int\n'
		+ '\t\treturn total(2);\n\n\tfunction total(k:Int):Int\n\t\treturn k;\n}\n';

	private static final PARAM_ONLY: String =
		'package a;\n\nclass Src {\n\tpublic function new() {}\n\n\tfunction total(k:Int):Int\n\t\treturn k;\n}\n';

	private static final SELF_SPLICED: String =
		"package a;\n\nclass Src {\n\tpublic function new() {}\n\n\tfunction total(k:Int):String\n\t\treturn '$this';\n}\n";

	private static final SHADOWED: String = 'class C {\n\tvar x:Int = 0;\n\n\tfunction f(y:Int) {\n\t\tx = y;\n\t}\n}\n';

	/** A moved static's caller is qualified only through the grammar: one that builds no qualifier refuses the move. */
	@:pin('control')
	@:killer('M-MOVE-STATIC-CALLER-REFUSAL')
	public function testAStaticCallerTheGrammarCannotQualifyRefusesTheMove(): Void {
		Assert.isTrue(moveStatic(CALLER, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(moveStatic(CALLER, refusingReferences()), 'the grammar builds no reference to "t" through "B"');
	}

	/** The grant of private access a moved body needs comes from the grammar: one that builds none refuses the move. */
	@:pin('control')
	@:killer('M-MOVE-GRANT-REFUSAL')
	public function testAnAccessGrantTheGrammarCannotBuildRefusesTheMove(): Void {
		Assert.isTrue(moveStatic(PRIVATE, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(
			moveStatic(PRIVATE, new RefusingConstructsPlugin(c -> new RefusingConstructs(c, ['pkg.A'], []))),
			'the grammar builds no grant of access to the private members of "pkg.A"'
		);
	}

	/** A moved body's read of a staying member is qualified through the grammar: one that builds no qualifier refuses. */
	@:pin('control')
	@:killer('M-HELPER-QUALIFY-REFUSAL')
	public function testAStayingMemberTheGrammarCannotQualifyRefusesTheHelper(): Void {
		Assert.isTrue(toHelper(READER, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(toHelper(READER, refusingReferences()), 'the grammar builds no reference to "count" through "src"');
	}

	/** A caller of a moved member is rewritten in a call frame the grammar builds: one that builds none refuses. */
	@:pin('control')
	@:killer('M-HELPER-CALL-FRAME-REFUSAL')
	public function testACallTheGrammarCannotFrameRefusesTheHelper(): Void {
		Assert.isTrue(toHelper(CALLED, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(toHelper(CALLED, refusingReferences()), 'the grammar builds no call of "total" through "SrcMath"');
	}

	/** The parameter a moved instance member takes for its source comes from the grammar: one that builds none refuses. */
	@:pin('control')
	@:killer('M-HELPER-PARAMETER-REFUSAL')
	public function testAParameterTheGrammarCannotBuildRefusesTheHelper(): Void {
		Assert.isTrue(toHelper(PARAM_ONLY, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(toHelper(PARAM_ONLY, refusingReferences()), 'the grammar builds no parameter "src" of "Src" for "total"');
	}

	/** A moved `$this` inside a string is spliced through the grammar: one that splices nothing refuses the helper. */
	@:pin('control')
	@:killer('M-HELPER-SPLICE-REFUSAL')
	public function testASpliceTheGrammarCannotBuildRefusesTheHelper(): Void {
		Assert.isTrue(toHelper(SELF_SPLICED, new HaxeQueryPlugin()).match(Ok(_, _)), 'the real grammar moves it');
		assertRefused(toHelper(SELF_SPLICED, refusingReferences()), 'the grammar splices no "src" into a string');
	}

	/** A captured rename is qualified through the grammar: one that builds no qualifier leaves the capture refused. */
	@:pin('control')
	@:killer('M-RENAME-QUALIFY-BUILT')
	public function testACaptureTheGrammarCannotQualifyStaysRefused(): Void {
		switch rename(new HaxeQueryPlugin()) {
			case Ok(text):
				Assert.isTrue(text.contains('this.x = x;'), text);
			case Err(message):
				Assert.fail(message);
		}
		Assert.isTrue(rename(refusingReferences()).match(Err(_)), 'a grammar that builds no qualifier leaves the capture');
	}

	private static function moveStatic(source: String, plugin: GrammarPlugin): MoveResult {
		return MoveMember.move(
			'pkg/A.hx', 'A', ['t'],
			'B', null, false, false, [{ file: 'pkg/A.hx', source: source }, { file: 'pkg/B.hx', source: DEST }],
			plugin, plugin.typeRefShape()
		);
	}

	private static function toHelper(source: String, plugin: GrammarPlugin): MoveResult {
		return MoveToHelper.move(
			'a/Src.hx', 'Src', ['total'],
			'SrcMath', 'a/SrcMath.hx', null, [{ file: 'a/Src.hx', source: source }], plugin, plugin.typeRefShape()
		);
	}

	private static function rename(plugin: GrammarPlugin): RenameResult {
		return Rename.rename(SHADOWED, 4, 13, 'x', plugin, plugin.refShape(), true);
	}

	private static function assertRefused(result: MoveResult, reason: String): Void {
		switch result {
			case Ok(_, _):
				Assert.fail('expected a refusal');
			case Err(message):
				Assert.isTrue(message.contains(reason), message);
		}
	}

	private static function refusingReferences(): GrammarPlugin {
		return new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], [], false, false, false, false, false, true));
	}

}
