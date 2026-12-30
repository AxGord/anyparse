package unit.check.common.members;

import anyparse.check.LintConfig;
import anyparse.check.common.members.MemberOrder;

/**
 * A property accessor belongs to the side its property is on: an instance `get_x` / `set_x` stands between the
 * constructor and the instance methods, a `static` one opens the static methods.
 */
class MemberOrderStaticAccessorTest extends Test {

	/** The order the rule asks for, both sides present: no finding. */
	private static final CANONICAL: String = 'class C {\n\n\tpublic static var ready(get, set): Bool;\n\n'
		+ '\tpublic var size(get, never): Int;\n\n\tpublic function new() {}\n\n'
		+ '\tprivate function get_size(): Int return 1;\n\n\tpublic function run(): Void {}\n\n'
		+ '\tprivate function walk(): Void {}\n\n\tprivate static function get_ready(): Bool return '
		+ 'true;\n\n\tprivate static inline function set_ready(v: Bool): Bool return v;\n\n'
		+ '\tpublic static function open(): Void {}\n\n\tprivate static function close(): Void {}\n\n}';

	@:pin('control')
	@:killer('M-MO-STATIC-ACCESSOR-RANK-OFF')
	public function testStaticAccessorsOpenTheStaticMethods(): Void {
		Assert.same([], violations(CANONICAL).map(v -> v.message));
	}

	/** A static accessor above the instance methods is reported, and the fix takes it to the static side. */
	@:pin('control')
	@:killer('M-MO-STATIC-ACCESSOR-RANK-OFF')
	public function testStaticAccessorAboveInstanceMethodsMoves(): Void {
		final src: String = 'class C {\n\n\tpublic static var ready(get, never):Bool;\n\n\tpublic function new() {}\n\n'
			+ '\tprivate static inline function get_ready():Bool {\n\t\treturn true;\n\t}\n\n\tpublic function run():Void {}\n\n'
			+ '\tpublic static function open():Void {}\n\n}\n';
		Assert.same([
			'type member \'run\' is out of canonical order: a public instance method must precede the static property accessor '
			+ '\'get_ready\''
		], violations(src).map(v -> v.message));
		final fixed: String = lintFixed(src);
		Assert.isTrue(fixed.indexOf('function run') < fixed.indexOf('function get_ready'), 'below the instance methods: $fixed');
		Assert.isTrue(fixed.indexOf('function get_ready') < fixed.indexOf('function open'), 'ahead of the static methods: $fixed');
		Assert.same([], violations(fixed).map(v -> v.message));
	}

	/** An `inline` half does not pull a static pair apart: the setter keeps its place below the getter. */
	@:pin('control')
	@:killer('M-MO-STATIC-ACCESSOR-PAIR-OFF')
	public function testStaticAccessorPairKeepsItsSourceOrder(): Void {
		final src: String = 'class C {\n\n\tpublic static var ready(get, set):Bool;\n\n'
			+ '\tprivate static function get_ready():Bool {\n\t\treturn true;\n\t}\n\n'
			+ '\tprivate static inline function set_ready(v:Bool):Bool {\n\t\treturn v;\n\t}\n\n\tpublic function run():Void {}\n\n}\n';
		final fixed: String = lintFixed(src);
		Assert.isTrue(fixed.indexOf('function run') < fixed.indexOf('function get_ready'), 'the pair moved: $fixed');
		Assert.isTrue(fixed.indexOf('function get_ready') < fixed.indexOf('function set_ready'), 'the pair kept its order: $fixed');
	}

	/** An instance accessor keeps its place ahead of the instance methods. */
	@:pin('control')
	@:killer('M-MO-INSTANCE-ACCESSOR-RANK-OFF')
	public function testInstanceAccessorStaysAheadOfInstanceMethods(): Void {
		final src: String = 'class C {\n\n\tpublic var size(get, never):Int;\n\n\tpublic function run():Void {}\n\n'
			+ '\tprivate function get_size():Int {\n\t\treturn 1;\n\t}\n\n}\n';
		final fixed: String = lintFixed(src);
		Assert.isTrue(fixed.indexOf('function get_size') < fixed.indexOf('function run'), 'ahead of the instance methods: $fixed');
	}

	private function violations(src: String): Array<Violation> {
		return CheckFixture.violations(configured(), src);
	}

	/** The source after a `lint --fix` run of the rule. The run skips a file off the default layout, so `src` is written in it. */
	private function lintFixed(src: String): String {
		return CheckFixture.lintFixed(configured(), [{ file: 'C.hx', source: src }]).files['C.hx'] ?? '';
	}

	/** The check under a config that sets no option, whatever this project's own `apq.json` says. */
	private function configured(): MemberOrder {
		final check: MemberOrder = new MemberOrder();
		final config: LintConfig = LintConfig.parse('{}');
		check.setConfigResolver(_ -> config);
		return check;
	}

}
