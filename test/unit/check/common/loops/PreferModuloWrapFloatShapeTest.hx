package unit.check.common.loops;

import anyparse.check.Check;
import anyparse.check.common.loops.PreferModuloWrap;
import anyparse.query.CanonicalEdit;

/** The Float wrap fix spells the same statements as the Int one: the sign of zero is no behaviour it keeps. */
class PreferModuloWrapFloatShapeTest extends Test {

	public function testFloatWrapIsTheIntWrapWithNoZeroReset(): Void {
		final src: String = 'class C {\n\tfunction f(v:Float):Void {\n\t\twhile (v >= 360) v -= 360;\n\t\twhile (v < 0) v += 360;\n\t}\n}';
		final text: String = ~/\s+/g.replace(fixed(src), ' ');
		Assert.isTrue(text.indexOf('v %= 360; if (v < 0) v += 360;') >= 0);
		Assert.equals(-1, text.indexOf('else'));
		Assert.equals(-1, text.indexOf('while'));
	}

	private function fixed(src: String): String {
		final check: Check = new PreferModuloWrap();
		final vs: Array<Violation> = CheckFixture.violations(check, src);
		return switch CanonicalEdit.canonicalize(src, CheckFixture.fixOf(check, src, vs), true, new HaxeQueryPlugin()) {
			case Ok(text): text;
			case Err(message): 'ERR: $message';
		};
	}

}
