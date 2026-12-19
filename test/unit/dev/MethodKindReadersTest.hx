package unit.dev;

import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import dev.ChangedMembers;
import dev.MutationReach;
import dev.MutationSchema;
import dev.ReachRow;

using StringTools;

/**
 * A `final` method, and a method of every type that hosts one, are read alike by the mutation and reach readers: the reach
 * plan switches each, the reach row seeds each, a copy stands for each and a changed one is named by its file's report.
 */
@:nullSafety(Strict) final class MethodKindReadersTest extends Test {

	/**
	 * One method in each type that hosts methods: a `final` one in a class, and
	 * one in an abstract class, an enum abstract, an interface and a final class.
	 */
	private static final SOURCE: String = 'package a;\n\nclass B {\n\n\tpublic final function f(): Int {\n\t\treturn 1;\n\t}\n}\n\n'
		+ 'abstract class K {\n\n\tpublic function k(): Int {\n\t\treturn 2;\n\t}\n}\n\n'
		+ 'enum abstract E(Int) {\n\n\tvar X = 1;\n\n\tpublic function g(): Int {\n\t\treturn 3;\n\t}\n}\n\n'
		+ 'interface I {\n\n\tfunction i(): Int;\n}\n\n'
		+ 'final class F {\n\n\tpublic function h(): Int {\n\t\treturn 4;\n\t}\n}\n';

	/** `SOURCE`'s outline as `hxq show --outline` prints it. */
	private static final OUTLINE: String = [
		'3-9  ClassDecl:B  class B',
		'5-7    FinalModifiedMember:f  public final function f(): Int',
		'11-17  AbstractClassDecl:K  abstract class K',
		'13-15    FnMember:k  public function k(): Int',
		'19-27  EnumAbstractDecl:E  enum abstract E(Int)',
		'21-21    VarMember:X  var X = 1',
		'23-25    FnMember:g  public function g(): Int',
		'29-32  InterfaceDecl:I  interface I',
		'31-31    FnMember:i  function i(): Int',
		'34-40  ClassForm:F  final class F',
		'36-38    FnMember:h  public function h(): Int'
	].join('\n');

	@:pin('control')
	@:killer('M-REACH-FINAL-METHOD-UNREAD', 'M-MEMBER-KINDS-METHOD-HOST-NARROWED', 'M-MEMBER-KINDS-FINAL-CLASS-UNREAD')
	public function testTheReachPlanSwitchesEveryMethodOfEveryHostingType(): Void {
		final changed: Map<String, Null<Array<String>>> = ['src/a/A.hx' => null];
		final plan: ReachPlan = MutationReach.plan(changed, file -> SOURCE, []);
		Assert.same([
			'a.A.B.f ClassDecl:B >> FnMember:f',
			'a.A.K.k AbstractClassDecl:K >> FnMember:k',
			'a.A.E.g EnumAbstractDecl:E >> FnMember:g',
			'a.A.I.i InterfaceDecl:I >> FnMember:i',
			'a.A.F.h ClassForm:F >> FnMember:h'
		], plan.targets.map(t -> '${t.member} ${t.select}'));
		Assert.same([], plan.unmapped);
	}

	@:pin('control')
	@:killer('M-ROW-FINAL-METHOD-UNREAD')
	public function testTheReachRowSeedsEveryMethodOfEveryHostingType(): Void {
		Assert.same(['a.B.f', 'a.K.k', 'a.E.g', 'a.I.i', 'a.F.h'], ReachRow.functionsOf(OUTLINE, 'a.A'));
	}

	@:pin('control')
	@:killer('M-SCHEMA-FINAL-KEYWORD-UNREAD')
	public function testACopyStandsForAFinalMethodAndOneOfAnAbstractClass(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final composed: SchemaFile = MutationSchema.compose(SOURCE, plugin.parseFile(SOURCE), plugin, [
			{ id: 1, select: 'ClassDecl:B >> FnMember:f', mutated: SOURCE.replace('return 1;', 'return -1;') },
			{ id: 2, select: 'AbstractClassDecl:K >> FnMember:k', mutated: SOURCE.replace('return 2;', 'return -2;') },
			{ id: 3, select: 'EnumAbstractDecl:E >> FnMember:g', mutated: SOURCE.replace('return 3;', 'return -3;') }
		]);
		Assert.same([null, null, null], composed.placements.map(p -> p.skip));
		Assert.same(['B', 'K', 'E'], composed.placements.map(p -> p.owner));
		Assert.isTrue(composed.text.contains('\tpublic final function __mut1_f(): Int {\n\t\treturn -1;'), composed.text);
		Assert.isTrue(composed.text.contains('\tpublic function __mut2_k(): Int {\n\t\treturn -2;'), composed.text);
		Assert.notNull(plugin.parseFile(composed.text));
	}

	@:pin('control')
	@:killer('M-CHANGED-MEMBERS-FINAL-METHOD-UNNAMED', 'M-CHANGED-MEMBERS-TYPE-KIND-NARROWED')
	public function testAChangedFinalMethodIsNamedAndAnAddedTypeOfAnyHostingKindNamesNothing(): Void {
		final said: Map<String, Null<Array<String>>> = ChangedMembers.of([
			'M src/a/A.hx  declarations  +16 -1',
			'    ~ FinalModifiedMember:f  +1 -1',
			'    + AbstractClassDecl:K  7 line(s)',
			'    + EnumAbstractDecl:E  9 line(s)',
			''
		].join('\n'));
		Assert.same(['f'], said['src/a/A.hx']);
	}

	/**
	 * A final method's own node holds the modifiers after its `final`: its copy keeps `final`, drops `override` as a
	 * preceding one is dropped, keeps a comment before the name, and a nested `macro` refuses the method.
	 */
	@:pin('control')
	@:killer('M-SCHEMA-NESTED-MODIFIER-UNREAD', 'M-SCHEMA-NAME-READ-AS-TEXT', 'M-SCHEMA-FINAL-KEYWORD-UNREAD')
	public function testACopyOfAFinalMethodReadsTheModifiersItsOwnNodeHolds(): Void {
		final source: String = 'package a;\n\nclass P {\n\n\tpublic function f(): Int {\n\t\treturn 0;\n\t}\n}\n\n'
			+ 'class B extends P {\n\n\tpublic final override function /* f stays */ f(): Int {\n\t\treturn 1;\n\t}\n\n'
			+ '\tfinal static macro function m() {\n\t\treturn null;\n\t}\n}\n';
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final composed: SchemaFile = MutationSchema.compose(source, plugin.parseFile(source), plugin, [
			{ id: 1, select: 'ClassDecl:B >> FnMember:f', mutated: source.replace('return 1;', 'return -1;') },
			{ id: 2, select: 'ClassDecl:B >> FnMember:m', mutated: source.replace('return null;', 'return macro null;') }
		]);
		Assert.same([null, 'a macro method'], composed.placements.map(p -> p.skip));
		Assert.isTrue(composed.text.contains('f(): Int { if (__mutOn(1)) return __mut1_f();'), composed.text);
		Assert.isTrue(composed.text.contains('\tpublic final function /* f stays */ __mut1_f(): Int {\n\t\treturn -1;'), composed.text);
		Assert.notNull(plugin.parseFile(composed.text));
	}

	/** A typedef's function field is no member a row names: its file stays unnamed beside a method's change. */
	@:pin('control')
	@:killer('M-CHANGED-MEMBERS-FN-FIELD-NAMED')
	public function testAChangedFunctionFieldLeavesItsFileUnnamed(): Void {
		final said: Map<String, Null<Array<String>>> = ChangedMembers.of([
			'M src/a/A.hx  declarations  +2 -2',
			'    ~ FnMember:run  +1 -1',
			'    ~ FnField:f  +1 -1',
			''
		].join('\n'));
		Assert.isTrue(said.exists('src/a/A.hx'));
		Assert.isNull(said['src/a/A.hx']);
	}

}
