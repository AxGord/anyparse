package unit.check.common.types;

import anyparse.check.Check;
import anyparse.check.common.types.CatchDynamic;
import anyparse.check.common.types.RedundantCastType;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

/**
 * The fixes that write a cast or a catch head ask the grammar's `Constructs` for it; a grammar that builds none gets no
 * edit from them instead of syntax the rule spelled itself.
 */
@:nullSafety(Strict)
class CastCatchFixWithoutConstructsTest extends Test {

	private static final CASES: Array<{ name: String, rule: Check, source: String }> = [
		{
			name: 'redundant-cast-type',
			rule: new RedundantCastType(),
			source: 'class Foo {}\nclass C {\n\tfunction f(v:Dynamic):Void {\n\t\tfinal a:Foo = cast(v, Foo);\n\t}\n}'
		},
		{
			name: 'catch-dynamic',
			rule: new CatchDynamic(),
			source: 'class C {\n\tpublic function f():Void {\n\t\ttry g() catch (e:Dynamic) {}\n\t}\n}'
		},
		{
			name: 'catch-dynamic bare',
			rule: new CatchDynamic(),
			source: 'class C {\n\tpublic function f():Void {\n\t\ttry g() catch (e) {}\n\t}\n}'
		}
	];

	/** Under the real grammar each fix writes an edit; under a grammar that builds no cast and no catch head, none. */
	@:pin('control')
	@:killer('M-RCT-CAST-UNBUILT')
	@:killer('M-CD-SWAP-HEAD-UNBUILT')
	@:killer('M-CD-BARE-HEAD-UNBUILT')
	public function testACastOrCatchFixWritesNothingWhereTheGrammarBuildsNone(): Void {
		for (entry in CASES) {
			final found: Array<Violation> = CheckFixture.violations(entry.rule, entry.source);
			final id: String = entry.name;
			Assert.equals(1, found.length, '$id flags its fixture');
			Assert.isTrue(CheckFixture.fixOf(entry.rule, entry.source, found).length > 0, '$id fixes its fixture');
			final refusing: RefusingConstructsPlugin = new RefusingConstructsPlugin(RefusingConstructs.withoutFragments);
			Assert.equals(0, CheckFixture.fixOf(entry.rule, entry.source, found, refusing).length, id);
		}
	}

}
