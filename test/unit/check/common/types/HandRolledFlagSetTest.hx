package unit.check.common.types;

import anyparse.check.common.types.HandRolledFlagSet;

/**
 * `hand-rolled-flag-set`: an `Int` enum abstract naming the OR of its own single-bit values is reported when the union is
 * spelled as an OR, or when the type's own `||` chains test each flag of a numeric union together with that union.
 */
class HandRolledFlagSetTest extends Test {

	private static final CONFIG: String = '{"rules": {"hand-rolled-flag-set": {"enabled": true, "bits": "anyparse.ds.Bits"}}}';
	private static final ENABLED: String = '{"rules": {"hand-rolled-flag-set": {"enabled": true}}}';

	/** Two flags and their union as numbers, each flag tested by `==` against itself and the union. */
	private static final TERNARY_SHAPE: String = 'enum abstract Shape(Int) {\n\tfinal Off = 0;\n\tfinal OneLine = 1;\n\tfinal Head = 2;\n'
		+ '\tfinal OneLineElseHead = 3;\n\n\tpublic inline function joinsBranches(): Bool {\n'
		+ '\t\treturn abstract == OneLine || abstract == OneLineElseHead;\n\t}\n\n'
		+ '\tpublic inline function keepsHead(): Bool {\n\t\treturn abstract == Head || abstract == OneLineElseHead;\n\t}\n}\n';

	@:pin('control')
	@:killer('M-HRFS-MEMBERSHIP')
	public function testTernaryShapeReported(): Void {
		final violations: Array<Violation> = CheckFixture.fixRunUnder(new HandRolledFlagSet(), TERNARY_SHAPE, CONFIG).violations;
		Assert.equals(1, violations.length);
		Assert.stringContains('`OneLineElseHead` is `OneLine | Head`', violations[0].message);
		Assert.stringContains('`anyparse.ds.Bits`', violations[0].message);
	}

	/** An ordinal list whose one range test names a value and its "union" is a code list, not a flag set. */
	@:pin('control')
	@:killer('M-HRFS-EVERY-FLAG')
	public function testOrdinalCodesWithOneRangeTestSilent(): Void {
		final source: String = 'enum abstract Level(Int) {\n\tfinal Debug = 0;\n\tfinal Info = 1;\n\tfinal Warn = 2;\n\tfinal Error = 3;\n'
			+ '\n\tpublic inline function severe(): Bool {\n\t\treturn abstract == Warn || abstract == Error;\n\t}\n}\n';
		Assert.equals(0, CheckFixture.fixRunUnder(new HandRolledFlagSet(), source, CONFIG).violations.length);
	}

	/** A union spelled as the OR of its flags is a flag set by its declaration alone. */
	@:pin('control')
	@:killer('M-HRFS-SPELLED')
	public function testSpelledUnionReported(): Void {
		final source: String = 'enum abstract Access(Int) {\n\tfinal Read = 1;\n\tfinal Write = 2;\n\tfinal ReadWrite = Read | Write;\n}\n';
		final violations: Array<Violation> = CheckFixture.fixRunUnder(new HandRolledFlagSet(), source, CONFIG).violations;
		Assert.equals(1, violations.length);
		Assert.stringContains('`ReadWrite` is `Read | Write`', violations[0].message);
	}

	/** Codes `0, 1, 2, 5`: `5` holds a bit no value names, so the type is a code list even where a test pairs `1` and `5`. */
	@:pin('control')
	@:killer('M-HRFS-UNNAMED-BIT')
	public function testCodesNotUnionsSilent(): Void {
		final source: String = 'enum abstract Code(Int) {\n\tfinal Zero = 0;\n\tfinal One = 1;\n\tfinal Two = 2;\n\tfinal Five = 5;\n\n'
			+ '\tpublic inline function odd(): Bool {\n\t\treturn abstract == One || abstract == Five;\n\t}\n}\n';
		Assert.equals(0, CheckFixture.fixRunUnder(new HandRolledFlagSet(), source, CONFIG).violations.length);
	}

	/** Single-bit values with no named union, held through the bit set, are already the shape the rule asks for. */
	@:pin('guard')
	public function testBitEnumWithoutUnionSilent(): Void {
		final source: String = 'import anyparse.ds.Bits;\n\nenum abstract Flag(Int) {\n\tfinal A = 1;\n\tfinal B = 2;\n\tfinal C = 4;\n'
			+ '}\n\nclass User {\n\tfinal flags: Bits<Flag> = new Bits<Flag>();\n}\n';
		Assert.equals(0, CheckFixture.fixRunUnder(new HandRolledFlagSet(), source, CONFIG).violations.length);
	}

	@:pin('control')
	@:killer('M-HRFS-MACRO')
	public function testMacroOnlyCodeSilent(): Void {
		final source: String = '#if macro\n$TERNARY_SHAPE#end\n';
		Assert.equals(0, CheckFixture.fixRunUnder(new HandRolledFlagSet(), source, CONFIG).violations.length);
	}

	/** With no `bits` option the standard library's bit set is advised. */
	public function testStandardBitsWithoutOption(): Void {
		final violations: Array<Violation> = CheckFixture.fixRunUnder(new HandRolledFlagSet(), TERNARY_SHAPE, ENABLED).violations;
		Assert.equals(1, violations.length);
		Assert.stringContains('`haxe.EnumFlags`', violations[0].message);
	}

}
