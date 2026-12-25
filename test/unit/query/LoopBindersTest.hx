package unit.query;

import anyparse.query.LoopBinders;

/** Which iteration a binding offset belongs to, and whether the binder there is its key (`LoopBinders.bindingAt`). */
class LoopBindersTest extends Test {

	/** One loop of each binder form, the last nested in another, beside a declaration that binds no loop. */
	private static final SOURCE: String = 'class C {\n\tfunction f() {\n\t\tvar held = made(zs);\n\t\tfor (x in xs) trace(x);\n'
		+ '\t\tfor (a in outer) for (k => v in inner) trace(a, k, v);\n\t}\n}\n';

	@:pin('control')
	@:killer('M-LOOP-KEY-AS-ELEMENT')
	public function testEachBinderNamesItsOwnIterableAndPart(): Void {
		Assert.equals('xs element', boundAt('for (x'));
		Assert.equals('outer element', boundAt('for (a'));
		Assert.equals('inner key', boundAt('for (k'));
		Assert.equals('inner element', boundAt('v in inner'));
	}

	/** A declaration is no iteration, though it too starts a node with a child. */
	@:pin('control')
	@:killer('M-LOOP-ANY-NODE')
	public function testADeclarationBindsNoLoop(): Void {
		Assert.equals('no loop', boundAt('var held'));
	}

	/** The iterable and the part of it bound where `text` starts in `SOURCE`. */
	private function boundAt(text: String): String {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final binding: Null<LoopBinding> = LoopBinders.bindingAt(plugin.parseFile(SOURCE), SOURCE.indexOf(text), plugin.refShape());
		return binding == null ? 'no loop' : '${binding.iterable.name} ${binding.isKey ? 'key' : 'element'}';
	}

}
