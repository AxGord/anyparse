package unit.check.common.members;

import anyparse.check.Check;
import anyparse.check.common.members.DefaultRepeatedArgument;
import anyparse.check.common.members.FieldInitAtDeclaration;
import anyparse.check.common.members.TrivialGetter;
import anyparse.query.GrammarPlugin;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using Lambda;

/**
 * The member fixes that give a declaration a value, mark a write past its accessor or qualify a shadowed reference ask
 * the grammar's `Constructs` for that text; a grammar that builds none gets no edit from them, never a crash or text the
 * rule spelled itself.
 */
@:nullSafety(Strict)
class MemberValueFixWithoutConstructsTest extends Test {

	/** The collapse moving a field's initializer onto its property gives no edit where the grammar gives no initial value. */
	@:pin('control')
	@:killer('M-TRIVIAL-GETTER-INIT-VALUE-SPELLED')
	public function testACollapseMovesNoInitializerWhereTheGrammarGivesNone(): Void {
		final rule: TrivialGetter = new TrivialGetter();
		final source: String = 'class C {\n\tpublic var active(get, never):Bool;\n\tprivate var _active:Bool = false;\n'
			+ '\tfunction get_active():Bool return _active;\n}';
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		Assert.equals(1, found.length);
		Assert.isTrue(CheckFixture.fixOf(rule, source, found).exists(e -> e.text.indexOf('false') >= 0), 'the value moves');
		Assert.equals(0, CheckFixture.fixOf(rule, source, found, refusingFragments()).length);
	}

	/** The collapse marking an outside write to bypass the kept setter gives no edit where the grammar marks no such write. */
	@:pin('control')
	@:killer('M-BACKING-FIELD-BYPASS-MARK-SPELLED')
	public function testACollapseMarksNoBypassWhereTheGrammarMarksNone(): Void {
		final rule: TrivialGetter = new TrivialGetter();
		final source: String = 'class C {\n\tpublic var active(get, set):Bool;\n\tprivate var _active:Bool;\n'
			+ '\tfunction get_active():Bool return _active;\n\tfunction set_active(v:Bool):Bool { redraw(); return _active = v; }\n'
			+ '\tfunction reset():Void { _active = true; }\n}';
		final found: Array<Violation> = CheckFixture.violations(rule, source);
		Assert.equals(1, found.length);
		Assert.isTrue(CheckFixture.fixOf(rule, source, found).exists(e -> e.text.indexOf('@:bypassAccessor') >= 0), 'the write is marked');
		Assert.equals(0, CheckFixture.fixOf(rule, source, found, refusingFragments()).length);
	}

	/** A subtype's read of the backing field is rewritten only where the grammar reaches the property through its receiver. */
	@:pin('control')
	@:killer('M-BACKING-FIELD-SHADOW-QUALIFIER-SPELLED')
	public function testASubtypeReadIsNotRewrittenWhereTheGrammarQualifiesNothing(): Void {
		final rule: TrivialGetter = new TrivialGetter();
		final files: Array<{ file: String, source: String }> = [
			{
				file: 'Base.hx',
				source: 'class Base {\n\tpublic var active(get, never):Bool;\n\tprivate var _active:Bool = false;\n'
					+ '\tfunction get_active():Bool return _active;\n}'
			},
			{ file: 'Sub.hx', source: 'class Sub extends Base {\n\tpublic function peek():Bool return _active;\n}' }
		];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		Assert.isTrue(editsTo(rule, files, CheckFixture.violationsIn(rule, files, plugin), plugin, 'Sub.hx') > 0, 'the read is rewritten');
		final refusing: GrammarPlugin = new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], ['active']));
		Assert.equals(0, editsTo(rule, files, CheckFixture.violationsIn(rule, files, refusing), refusing, 'Sub.hx'));
	}

	/** Moving a constructor write onto the field's declaration gives no edit where the grammar gives no initial value. */
	@:pin('control')
	@:killer('M-FIELD-INIT-VALUE-SPELLED')
	public function testAFieldGetsNoInitializerWhereTheGrammarGivesNone(): Void {
		final rule: FieldInitAtDeclaration = new FieldInitAtDeclaration();
		final source: String = 'class C {\n\tprivate var _a:Array<Int>;\n\tpublic function new() {\n\t\t_a = new Array<Int>();\n\t}\n}';
		Assert.isTrue(CheckFixture.fixedSource(rule, source).indexOf('private var _a:Array<Int> = new Array<Int>();') >= 0);
		Assert.equals(source, CheckFixture.fixedSource(rule, source, refusingFragments()));
	}

	/** A parameter gets no default value, and no call site loses its argument, where the grammar gives no default value. */
	@:pin('control')
	@:killer('M-DEFAULT-REPEATED-VALUE-SPELLED')
	public function testAParameterGetsNoDefaultWhereTheGrammarGivesNone(): Void {
		final rule: DefaultRepeatedArgument = new DefaultRepeatedArgument();
		final files: Array<{ file: String, source: String }> = [{
			file: 'C.hx',
			source: 'class K {\n\tpublic static inline final T:Int = 3000;\n}\nclass S {\n\tpublic static function d(ms:Int):Bool return '
				+ 'true;\n}\nclass U {\n\tfunction f():Void {\n\t\tS.d(K.T);\n\t\tS.d(K.T);\n\t}\n}'
		}];
		final plugin: GrammarPlugin = new HaxeQueryPlugin();
		Assert.isTrue(editsTo(rule, files, CheckFixture.violationsIn(rule, files, plugin), plugin) > 0, 'the default is declared');
		final refusing: GrammarPlugin = refusingFragments();
		Assert.equals(0, editsTo(rule, files, CheckFixture.violationsIn(rule, files, refusing), refusing));
	}

	private static function refusingFragments(): GrammarPlugin {
		return new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
	}

	/** How many edits `fixer`'s cross-file fix of `found` makes over `files` under `plugin`, only to `file` when one is named. */
	private static function editsTo(
		fixer: CrossFileFix, files: Array<{ file: String, source: String }>, found: Array<Violation>, plugin: GrammarPlugin, ?file: String
	): Int {
		var count: Int = 0;
		for (group in fixer.crossFileFix(files, found, plugin, CheckFixture.index(files, plugin)))
			for (slice in group)
				if (file == null || slice.file == file) count += slice.edits.length;
		return count;
	}

}
