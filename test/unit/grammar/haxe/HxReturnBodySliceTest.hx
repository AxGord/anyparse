package unit.grammar.haxe;

import anyparse.format.BodyPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.HxModuleWriter;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * ω-return-body — `opt.returnBody:BodyPolicy` driving the separator
 * between `return` and its value expression at `HxStatement.ReturnStmt`.
 * Mirrors `ifBody` / `forBody` / `whileBody` / `doBody` shape: same
 * `bodyPolicyWrap` macro path, same 4-value `BodyPolicy` enum
 * (`Same` / `Next` / `FitLine` / `Keep`).
 *
 * Default is `FitLine` — the only `*Body` knob that does NOT default
 * to `Next`, because haxe-formatter's effective `sameLine.returnBody:
 * @:default(Same)` semantics wrap long values via a separate
 * `wrapping.maxLineLength` pass. Strict `Same` (no wrap) requires an
 * explicit `hxformat.json` override.
 *
 * The sibling JSON knob `sameLine.returnBodySingleLine` (ω-return-body-
 * single-line) refines the policy for returns whose value renders as a
 * single line — literals, idents, ternaries, array / object /
 * comprehension literals, calls. Control-flow / block values
 * (`if` / `switch` / `for` / `while` / `try` / `{ … }`) keep using
 * `returnBody`. The runtime split lives in `bodyPolicyWrap` via the
 * `bodyPolicySingleLine('returnBodySingleLine', '<ctor>'...)` knob on
 * `HxStatement.ReturnStmt`, mirroring the fork's `shouldReturnBeSameLine`
 * AST classification. Default `FitLine` keeps single-line behaviour
 * byte-identical to pre-slice (single-line values went through the
 * `FitLine` `returnBody`; they now go through the `FitLine`
 * `returnBodySingleLine`).
 */
@:nullSafety(Strict) class HxReturnBodySliceTest extends Test {

	private static final SAME_CONFIG: String =
		'{"wrapping": {"maxLineLength": 120}, "sameLine": {"returnBody": "same", "returnBodySingleLine": "same"}}';

	private static final RETURN_CALL_SRC: String = 'class C {\n\tfunction f() {\n'
		+ '\t\treturn LintDiff.compare(LintDiff.tally(LintDiff.parseReport(before), root, identities), '
		+ 'LintDiff.tally(LintDiff.parseReport(after), root, identities));\n\t}\n}';

	public function new(): Void {
		super();
	}

	public function testDefaultIsFitLine(): Void {
		final defaults: HxModuleWriteOptions = HaxeFormat.instance.defaultWriteOptions;
		Assert.equals(BodyPolicy.FitLine, defaults.returnBody);
	}

	public function testSameKeepsValueFlat(): Void {
		final out: String = writeWith('class M { function f():Int { return 1; } }', BodyPolicy.Same);
		Assert.isTrue(out.indexOf('return 1;') != -1, 'expected `return 1;` flat in: <$out>');
	}

	public function testNextBreaksShortValue(): Void {
		final out: String = writeWith('class M { function f():Int { return 1; } }', BodyPolicy.Next);
		Assert.isTrue(out.indexOf('return\n') != -1, 'expected hardline after `return` in: <$out>');
		Assert.isTrue(out.indexOf('return 1;') == -1, 'did not expect `return 1;` flat in: <$out>');
	}

	public function testFitLineFitsShortValueFlat(): Void {
		final out: String = writeWith('class M { function f():Int { return 1; } }', BodyPolicy.FitLine);
		Assert.isTrue(out.indexOf('return 1;') != -1, 'expected `return 1;` flat (fits lineWidth) in: <$out>');
	}

	public function testFitLineBreaksLongValue(): Void {
		final buf: StringBuf = new StringBuf();
		for (_ in 0...200) buf.add('-');
		final longLit: String = '"${buf.toString()}"';
		final src: String = 'class M { function f():String { return $longLit; } }';
		final out: String = writeWith(src, BodyPolicy.FitLine);
		Assert.isTrue(out.indexOf('return\n') != -1, 'expected break before long value (>lineWidth) in: <$out>');
	}

	public function testVoidReturnUnaffected(): Void {
		final out: String = writeWith('class M { function f():Void { return; } }', BodyPolicy.Next);
		Assert.isTrue(out.indexOf('return;') != -1, 'void `return;` must stay flat regardless of policy in: <$out>');
		Assert.isTrue(out.indexOf('return\n') == -1, 'void `return;` must not break in: <$out>');
	}

	/**
	 * F. Single-expr body anti-wrap — when `returnBody = FitLine` (default)
	 * and the value expression has its own internal hardlines (e.g. a call
	 * with a function-block argument), `return` must stay inline-with-space
	 * before the value's first line. The width-driven break exists only to
	 * handle long FLAT values; multiline values already render across lines
	 * and adding a kw-side break+nest just over-indents the body.
	 *
	 * Real-world fixture: `issue_546_wrapping_and_arrow_function.hxtest`.
	 */
	public function testFitLineMultilineValueStaysInline(): Void {
		final src: String = 'class M { static function f():Int { return foo(function() { var x = 1; return x; }); } }';
		final out: String = writeWith(src, BodyPolicy.FitLine);
		Assert.isTrue(out.indexOf('return foo(') != -1, 'expected `return foo(` inline (multiline body) in: <$out>');
		Assert.isTrue(out.indexOf('return\n') == -1, 'multiline value must NOT trigger kw-side break in: <$out>');
	}

	public function testConfigLoaderMapsReturnBodySame(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{"sameLine": {"returnBody": "same"}}');
		Assert.equals(BodyPolicy.Same, opts.returnBody);
	}

	public function testConfigLoaderMapsReturnBodyNext(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{"sameLine": {"returnBody": "next"}}');
		Assert.equals(BodyPolicy.Next, opts.returnBody);
	}

	public function testConfigLoaderMapsReturnBodyFitLine(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{"sameLine": {"returnBody": "fitLine"}}');
		Assert.equals(BodyPolicy.FitLine, opts.returnBody);
	}

	public function testConfigLoaderMissingKeyKeepsDefault(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{}');
		Assert.equals(BodyPolicy.FitLine, opts.returnBody);
	}

	public function testConfigLoaderMapsReturnBodySingleLine(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson(
			'{"sameLine": {"returnBody": "next", "returnBodySingleLine": "same"}}'
		);
		Assert.equals(BodyPolicy.Next, opts.returnBody);
		Assert.equals(BodyPolicy.Same, opts.returnBodySingleLine);
	}

	public function testConfigLoaderReturnBodySingleLineDefault(): Void {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{}');
		Assert.equals(BodyPolicy.FitLine, opts.returnBodySingleLine);
	}

	/**
	 * `same` keeps the value on the `return` line, so a value that can wrap does its wrapping
	 * after the glued head rather than moving to the next line whole — the reading of
	 * `sameLine.returnBody` / `returnBodySingleLine` the option documents.
	 */
	@:pin('control')
	@:killer('M-RETURN-SAME-WIDTH-BREAK')
	public function testSameKeepsAWrappableValueOnTheReturnLine(): Void {
		final expected: String = 'class C {\n\tfunction f() {\n\t\treturn LintDiff.compare(LintDiff.tally(LintDiff.parseReport(before), '
			+ 'root, identities),\n\t\t\tLintDiff.tally(LintDiff.parseReport(after), root, identities));\n\t}\n}';
		final out: String = HxWriteFixture.triviaWrite(RETURN_CALL_SRC, SAME_CONFIG);
		Assert.equals(expected, out);
		Assert.equals(out, HxWriteFixture.triviaWrite(out, SAME_CONFIG));
	}

	/**
	 * The other half of `same`: a value with no break opportunity of its own that overflows
	 * glued still moves to the next line, which is what the fork does under the same key.
	 */
	@:pin('guard')
	public function testSameStillBreaksAnOverWideValueThatCannotWrap(): Void {
		final dashes: String = ''.lpad('-', 200);
		final src: String = 'class C {\n\tfunction f():String {\n\t\treturn "$dashes";\n\t}\n}';
		final out: String = HxWriteFixture.triviaWrite(src, SAME_CONFIG);
		Assert.equals('class C {\n\tfunction f():String {\n\t\treturn\n\t\t\t"$dashes";\n\t}\n}', out);
	}

	/**
	 * A control-flow value (`switch`, `if`, a block…) stays on the `return` line under `same` whatever
	 * its head measures: it is told apart by its ctor, so no kept source break can move it.
	 */
	@:pin('control')
	@:killer('M-RETURN-SAME-MULTILINE-PROBED')
	public function testSameKeepsAControlFlowValueOnTheReturnLine(): Void {
		final config: String = '{"wrapping": {"maxLineLength": 140, "conditionWrapping": {"defaultWrap": "fillLineWithLeadingBreak", '
			+ '"rules": [{"conditions": [{"cond": "exceedsMaxLineLength", "value": 0}], "type": "noWrap"}]}}, "sameLine": '
			+ '{"returnBody": "same", "returnBodySingleLine": "same", "ifBody": "fitLine"}}';
		final out: String = HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\tif (inner != declared && ~/\\s+/g.replace(typed, \'\') == ~/\\s+/g.replace(inner, \'\') '
			+ '&& !cores.contains(given)) return switch nullableValue(inner, file, c) {\n\t\t\tcase true: typed;\n'
			+ '\t\t\tcase false: declared;\n\t\t\tcase null: null;\n\t\t};\n\t}\n}',
			config
		);
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\tif (\n\t\t\tinner != declared && ~/\\s+/g.replace(typed, \'\') '
			+ '== ~/\\s+/g.replace(inner, \'\') && !cores.contains(given)\n\t\t) return switch nullableValue(inner, file, c) {\n'
			+ '\t\t\tcase true: typed;\n\t\t\tcase false: declared;\n\t\t\tcase null: null;\n\t\t};\n\t}\n}',
			out
		);
		Assert.equals(out, HxWriteFixture.triviaWrite(out, config));
	}

	/**
	 * Whether the value moves under `return` is decided by the AST, not by a source break the writer
	 * keeps: an object literal written on one line or across three gives the same placement.
	 */
	@:pin('guard')
	public function testSamePlacesTheValueAlikeForEitherObjectSpelling(): Void {
		final oneLine: String = HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\treturn '
			+ 'someFunctionCall(\'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\', {'
			+ 'a: 1, b: 2});\n\t}\n}',
			SAME_CONFIG
		);
		final threeLines: String = HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\treturn '
			+ 'someFunctionCall(\'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\', {'
			+ '\n\t\t\ta: 1,\n\t\t\tb: 2\n\t\t});\n\t}\n}',
			SAME_CONFIG
		);
		Assert.stringContains('\t\treturn\n\t\t\tsomeFunctionCall(', oneLine);
		Assert.stringContains('\t\treturn\n\t\t\tsomeFunctionCall(', threeLines);
	}

	/**
	 * A value whose Doc spans lines (a function-literal or commented-array argument) still moves under
	 * `return` when its glued first line overflows: only a control-flow ctor stays, not any multi-line Doc.
	 */
	@:pin('control')
	@:killer('M-RETURN-SAME-EXEMPTS-BY-DOC')
	public function testSameMovesAMultilineValueThatIsNotControlFlow(): Void {
		final long: String = '\'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\'';
		final withFunction: String = HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\treturn someFunctionCall($long, function() {\n\t\t\tfoo();\n\t\t});\n\t}\n}', SAME_CONFIG
		);
		final withComment: String = HxWriteFixture.triviaWrite(
			'class C {\n\tfunction f() {\n\t\treturn someFunctionCall($long, [\n\t\t\t1, // c\n\t\t\t2\n\t\t]);\n\t}\n}', SAME_CONFIG
		);
		Assert.stringContains('\t\treturn\n\t\t\tsomeFunctionCall(', withFunction);
		Assert.stringContains('\t\treturn\n\t\t\tsomeFunctionCall(', withComment);
	}

	private inline function writeWith(src: String, policy: BodyPolicy): String {
		final opts: HxModuleWriteOptions = HxWriteOptionsKit.strictJson('{}');
		// ω-return-body-single-line: set both axes so these mechanism tests
		// observe `policy` regardless of whether the return value renders as a
		// single line (driven by `returnBodySingleLine`) or multi-line / control-
		// flow (driven by `returnBody`). The single-value fixtures here are
		// single-line, so without the single-line field they'd silently fall to
		// its default and ignore `policy`.
		opts.returnBody = policy;
		opts.returnBodySingleLine = policy;
		return HxModuleWriter.write(HaxeModuleParser.parse(src), opts);
	}

}
