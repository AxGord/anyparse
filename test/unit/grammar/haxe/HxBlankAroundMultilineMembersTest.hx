package unit.grammar.haxe;

import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import utest.Assert;
import utest.Test;

/**
 * ω-blank-around-multiline-members — a member that renders across more than
 * one line is separated from its neighbours by a blank line.
 *
 * The discriminating case is `testSourceMultilineThatCollapsesGetsNoBlank`:
 * the predicate has to be asked of the RENDERED Doc, not of the source shape.
 * A source-shape answer would put a blank around a declaration that ends up
 * on one line — separating nothing from nothing.
 */
@:nullSafety(Strict) class HxBlankAroundMultilineMembersTest extends Test {

	private static final WIDE: String = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

	/** Knob on: one blank line around any multi-line member. */
	private static final ON: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140}, '
		+ '"emptyLines": {"aroundMultilineFields": 1}}';

	/** Same config with the knob absent — the pre-slice behaviour. */
	private static final OFF: String = '{"indentation": {"character": "tab", "tabWidth": 4}, "wrapping": {"maxLineLength": 140}}';

	/**
	 * Knob on, plus the array config that lets a fitting literal collapse —
	 * the only way a source-multiline member can come back single-line, which
	 * is what separates a Doc-measured predicate from a source-shape one.
	 */
	private static final ON_COLLAPSING: String = '{"indentation": {"character": "tab", "tabWidth": 4}, '
		+ '"wrapping": {"maxLineLength": 140, "arrayWrap": {"defaultWrap": "ignore", "rules": ['
		+ '{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}}, '
		+ '"emptyLines": {"aroundMultilineFields": 1}}';

	public function new(): Void {
		super();
	}

	/**
	 * The same measurement at the other seam: the blank lands between a multi-line member and the
	 * single-line one that follows it.
	 */
	@:pin('control')
	@:killer('M-BLANK-MULTILINE-OFF')
	public function testBlankAppearsBetweenMultilineAndSingleLine(): Void {
		final src: String =
			'class C {\n\tstatic final a:Array<String> = [\n\t\t\'$WIDE\',\n\t\t\'$WIDE\'\n\t];\n\tstatic final b:Int = 1;\n}';
		Assert.isTrue(
			write(src, ON).indexOf('];\n\n\tstatic final b') != -1, 'expected a blank after the multi-line member in:\n<${write(src, ON)}>'
		);
	}

	/**
	 * The knob's own shape: a member whose source spans lines gains a blank line above it.
	 *
	 * The `blankAroundMultilineExprs` splices are what measure it. `M-BLANK-MULTILINE-OFF` wires
	 * the empty triple whatever the grammar asked for, and this fixture and
	 * `testBlankAppearsBetweenMultilineAndSingleLine` are the only two the cut takes down
	 * outside the oracle-driven CLI e2e classes.
	 */
	@:pin('control')
	@:killer('M-BLANK-MULTILINE-OFF')
	public function testBlankAppearsBeforeAMultilineMember(): Void {
		final src: String =
			'class C {\n\tstatic final a:Int = 1;\n\tstatic final b:Array<String> = [\n\t\t\'$WIDE\',\n\t\t\'$WIDE\'\n\t];\n}';
		Assert.isTrue(
			write(src, ON).indexOf('= 1;\n\n\tstatic final b') != -1,
			'expected a blank before the multi-line member in:\n<${write(src, ON)}>'
		);
	}

	public function testTwoSingleLineMembersStayTogether(): Void {
		final src: String = 'class C {\n\tstatic final a:Int = 1;\n\tstatic final b:Int = 2;\n}';
		Assert.isTrue(write(src, ON).indexOf('= 1;\n\tstatic final b') != -1, 'single-line neighbours must not gain a blank');
	}

	public function testExistingBlankIsNotDoubled(): Void {
		final src: String =
			'class C {\n\tstatic final a:Array<String> = [\n\t\t\'$WIDE\',\n\t\t\'$WIDE\'\n\t];\n\n\tstatic final b:Int = 1;\n}';
		Assert.isTrue(write(src, ON).indexOf('];\n\n\n') == -1, 'the knob tops the gap up, it does not add to it');
	}

	public function testSourceMultilineThatCollapsesGetsNoBlank(): Void {
		// Written across lines but short enough to come back as one — no blank.
		final src: String = 'class C {\n\tstatic final a:Array<Int> = [\n\t\t1,\n\t\t2\n\t];\n\tstatic final b:Int = 1;\n}';
		final out: String = write(src, ON_COLLAPSING);
		Assert.isTrue(out.indexOf('[1, 2];') != -1, 'precondition: the literal must collapse in:\n<$out>');
		Assert.isTrue(out.indexOf('];\n\n') == -1, 'a collapsed member is single-line and separates nothing');
	}

	public function testKnobOffIsByteIdentical(): Void {
		final src: String =
			'class C {\n\tstatic final a:Array<String> = [\n\t\t\'$WIDE\',\n\t\t\'$WIDE\'\n\t];\n\tstatic final b:Int = 1;\n}';
		Assert.isTrue(write(src, OFF).indexOf('];\n\tstatic final b') != -1, 'with the knob absent the gap stays as authored');
	}

	/** Enum constructors and typedef fields do not read the knob: one written over several lines stays tight. */
	@:pin('guard')
	public function testAnEnumAndATypedefStayTight(): Void {
		final enumSrc: String = 'enum E {\n\tA;\n\tB(\n\t\t// note\n\t\tx:Int\n\t);\n\tC;\n}\n';
		Assert.equals(enumSrc, write(enumSrc, ON));
		final typedefSrc: String = 'typedef T = {\n\tvar a:Int;\n\tvar b:{\n\t\t// note\n\t\tx:Int\n\t};\n\tvar c:Int;\n}\n';
		Assert.equals(typedefSrc, write(typedefSrc, ON));
	}

	/** A count above one is capped by `maxAnywhereInFile`, and a gap the source already keeps blank is not topped up to it. */
	@:pin('guard')
	public function testTheCountFillsAnEmptyGapUpToTheCap(): Void {
		final head: String = 'class C {\n\tvar a:Int;';
		final tail: String = '\tvar b:Array<Int> = [\n\t\t// note\n\t\t1\n\t];\n}\n';
		final capped: String = '{"emptyLines": {"aroundMultilineFields": 2}}';
		final uncapped: String = '{"emptyLines": {"aroundMultilineFields": 2, "maxAnywhereInFile": 5}}';
		Assert.equals('$head\n\n$tail', write('$head\n$tail', capped));
		Assert.equals('$head\n\n\n$tail', write('$head\n$tail', uncapped));
		Assert.equals('$head\n\n$tail', write('$head\n\n$tail', uncapped));
	}

	public function testWriterIsItsOwnFixedPoint(): Void {
		final src: String =
			'class C {\n\tstatic final a:Array<String> = [\n\t\t\'$WIDE\',\n\t\t\'$WIDE\'\n\t];\n\tstatic final b:Int = 1;\n}';
		final once: String = write(src, ON);
		Assert.equals(once, write(once, ON), 'a second pass must reproduce the first');
	}

	private static inline function write(src: String, config: String): String {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(config);
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opts);
	}

}
