package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.HxModuleWriter;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

/**
 * The `fit` value of the four `lineEnds.metadata*` keys places a metadata run by width and by the
 * simplicity the grammar's predicate reads off each metadata, never by the source layout.
 */
class MetadataLineEndFitTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;
	private static final MAX_LINE: Int = 140;

	/** The two weight anchors, each metadata on a line of its own: a call metadata on a one-liner and an expression pair on one. */
	private static final LISTENERS: String = 'class C {\n\t@:op(a())\n\tpublic inline function dispatch():Void dispatchWithFlag(false);\n\n'
		+ '\t@:listen(keys - 1)\n\t@:listen(keys - 2)\n\tprivate function key():Void log.push(\'key\');\n}\n';

	/** One simple metadata stays on the line of the declaration it annotates when that line fits. */
	@:pin('control')
	@:killer('M-META-FIT-ONE-BREAKS', 'M-META-FIT-TYPE-UNWIRED', 'M-META-FIT-MEMBER-UNWIRED')
	public function testOneSimpleMetadataJoinsTheDeclarationLine(): Void {
		Assert.equals(
			'@:nullSafety final class X {\n\t@:from public static inline function f(v:Int):Int {}\n\n\t@:xml(\'a\') public var a:Int;\n\n'
			+ '\t@:describe(\'text\') function g() {}\n}\n',
			fit(
				'@:nullSafety final class X {\n\t@:from public static inline function f(v:Int):Int {}\n\n'
				+ '\t@:xml(\'a\') public var a:Int;\n\n\t@:describe(\'text\') function g() {}\n}\n'
			)
		);
	}

	/** One simple metadata whose declaration line would pass the maximum takes a line of its own. */
	@:pin('control')
	@:killer('M-META-FIT-ONE-GLUES')
	public function testOneSimpleMetadataPastTheMaximumTakesItsOwnLine(): Void {
		Assert.equals(
			'class X {\n\t@:from\n\tpublic static inline function veryLongFunctionNameToPushPastTheLimit(argumentNumberOne:Int, '
			+ 'argumentNumberTwo:String, third:Int):Int {}\n\n\t@:describe(\'${run(110)}\')\n\tfunction g() {}\n}\n',
			fit(
				'class X {\n\t@:from public static inline function veryLongFunctionNameToPushPastTheLimit(argumentNumberOne:Int, '
				+ 'argumentNumberTwo:String, third:Int):Int {}\n\n\t@:describe(\'${run(110)}\') function g() {}\n}\n'
			)
		);
	}

	/** A line of exactly the maximum width fits; one column more does not. */
	@:pin('control')
	@:killer('M-META-FIT-ONE-OFF-BY-ONE')
	public function testADeclarationLineOfExactlyTheMaximumKeepsItsMetadata(): Void {
		Assert.equals(
			'@:xml(\'${run(119)}\') class Y0 {}\n\n@:xml(\'${run(120)}\')\nclass Y1 {}\n',
			fit('@:xml(\'${run(119)}\') class Y0 {}\n\n@:xml(\'${run(120)}\') class Y1 {}\n')
		);
	}

	/** Several short metadata that fit share the line of the declaration they annotate. */
	@:pin('control')
	@:killer('M-META-FIT-ROW-UNGROUPED', 'M-META-FIT-LAST-NEVER-GLUES', 'M-META-FIT-KEEPS-LINE-LONE-ONLY')
	public function testSeveralShortMetadataJoinTheDeclarationLine(): Void {
		Assert.equals(
			'@:access(a.B) @:nullSafety(Strict) abstract class C {\n\t@:describe(\'text\') @:access(pkg.Type) function g() {}\n\n'
			+ '\t@:nullSafety(Off) @:bindable public var x:Int;\n}\n',
			fit(
				'@:access(a.B)\n@:nullSafety(Strict)\nabstract class C {\n\t@:describe(\'text\') @:access(pkg.Type)\n\tfunction g() {}\n\n'
				+ '\t@:nullSafety(Off) @:bindable public var x:Int;\n}\n'
			)
		);
	}

	/** Several short metadata whose row passes the maximum go one per line; the last keeps the declaration's line. */
	@:pin('control')
	@:killer('M-META-FIT-ROW-NEVER-BREAKS')
	public function testARowPastTheMaximumIsOneMetadataPerLine(): Void {
		Assert.equals(
			'@:access(some.very.long.package.path.TypeName)\n@:access(another.very.long.package.path.TypeName)\n'
			+ '@:access(third.very.long.pkg.TypeNameLonger) class C {}\n',
			fit(
				'@:access(some.very.long.package.path.TypeName) @:access(another.very.long.package.path.TypeName) '
				+ '@:access(third.very.long.pkg.TypeNameLonger) class C {}\n'
			)
		);
	}

	/**
	 * Several arguments, an object or a function make a metadata complex, and a call is never short: such a metadata stands on
	 * its own line, and a short metadata after it keeps the declaration's line.
	 */
	@:pin('control')
	@:killer('M-META-FIT-ARGS-IGNORED', 'M-META-FIT-ROW-GLUES', 'M-META-FIT-CONTAINER-PLAIN')
	public function testAComplexMetadataStandsOnItsOwnLine(): Void {
		Assert.equals(
			'class C {\n\t@:build(a().b())\n\t@:a var t:Int;\n\n\t@:overload(function(a:Int):Void {})\n\tfunction o() {}\n\n'
			+ '\t@:a(1, 2)\n\tvar u:Int;\n\t@:a({x: 1})\n\tvar v:Int;\n}\n',
			fit(
				'class C {\n\t@:build(a().b()) @:a var t:Int;\n\t@:overload(function(a:Int):Void {}) function o() {}\n\n'
				+ '\t@:a(1, 2) var u:Int;\n\t@:a({x: 1}) var v:Int;\n}\n'
			)
		);
	}

	/**
	 * A call-bearing metadata is never short: it never shares a line with another metadata, nor, after one, with its
	 * declaration, while a lone one rides the declaration's line.
	 */
	@:pin('control')
	@:killer('M-META-SHORT-CALL-ALLOWED')
	public function testACallMetadataNeverJoinsAnotherMetadata(): Void {
		Assert.equals(
			'@:build(m.B.build())\n@:nullSafety(Strict) class A {\n\t@:op(a()) public function f():Void {}\n}\n',
			fit('@:build(m.B.build())\n@:nullSafety(Strict)\nclass A {\n\t@:op(a())\n\tpublic function f():Void {}\n}\n')
		);
		Assert.equals(
			'@:nullSafety(Strict)\n@:build(m.B.build())\nclass A {}\n', fit('@:nullSafety(Strict) @:build(m.B.build()) class A {}\n')
		);
	}

	/**
	 * Beside a call-bearing metadata, which stands alone, a segment of short neighbours is measured as a row of its own:
	 * one line when it fits, else one metadata per line within the maximum, its last keeping the declaration's line.
	 */
	@:pin('control')
	@:killer('M-META-FIT-SEG-ALL-SHORT-ONLY', 'M-META-FIT-ROW-UNGROUPED')
	public function testAShortSegmentBesideACallMetadataWrapsWithinTheMaximum(): Void {
		final shorts: Array<String> = [ for (c in ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h']) '@:' + [ for (_ in 0...17) c ].join('') ];
		final wide: String = '@:build(m.B.build())\n' + shorts.join('\n') + ' class A {}\n';
		final fitting: String = '@:a @:b\n@:build(m.B.build())\n@:c @:d class B {}\n';
		Assert.equals(wide, fit('@:build(m.B.build()) ' + shorts.join(' ') + ' class A {}\n'));
		Assert.equals(fitting, fit('@:a @:b @:build(m.B.build()) @:c @:d class B {}\n'));
		Assert.equals(wide, plain('@:build(m.B.build()) ' + shorts.join(' ') + ' class A {}\n'));
		Assert.equals(fitting, plain('@:a @:b @:build(m.B.build()) @:c @:d class B {}\n'));
	}

	/** Under `none` every metadata run keeps the source's own layout, whatever its metadata. */
	@:pin('guard')
	public function testNoneKeepsEveryRunAsTheSourceHasIt(): Void {
		final opt: HxModuleWriteOptions = options();
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.None;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.None;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.None;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.None;
		final src: String = '@:build(m.B.build())\n@:nullSafety(Strict)\nclass A {\n\t@:nullSafety(Off)\n\t@:bindable public var x:Int;\n\n'
			+ '\t@SuppressWarnings(\'checkstyle:InnerAssignment\') @:op(A -= B) public function sub():Void {}\n\n'
			+ '\t@:a @:b\n\tfunction g():Void {}\n}\n';
		Assert.equals(src, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt));
	}

	/** A single-quoted string that interpolates weighs as a string: a simple argument. */
	@:pin('control')
	@:killer('M-META-FIT-ARG-WEIGHT-OVER')
	public function testAnInterpolatedStringArgumentIsSimple(): Void {
		Assert.equals(
			'class C {\n\t@:describe(\'$$x text\') function h() {}\n}\n',
			fit('class C {\n\t@:describe(\'$$x text\')\n\tfunction h() {}\n}\n')
		);
	}

	/** A string argument that spans lines, single- or double-quoted, is no simple argument. */
	@:pin('control')
	@:killer('M-META-FIT-MULTILINE-PLAIN', 'M-META-FIT-MULTILINE-DOUBLE-PLAIN')
	public function testAStringArgumentSpanningLinesIsComplex(): Void {
		Assert.equals('@:cppFileCode(\'a\nb\')\nclass Q {}\n', fit('@:cppFileCode(\'a\nb\') class Q {}\n'));
		Assert.equals('@:cppFileCode("a\nb")\nclass Q {}\n', fit('@:cppFileCode("a\nb") class Q {}\n'));
	}

	/** A dotted path is a simple argument. */
	@:pin('control')
	@:killer('M-META-FIT-ARG-WEIGHT-OVER')
	public function testADottedPathArgumentIsSimple(): Void {
		Assert.equals('@:access(pkg.sub.Type) class C {}\n', fit('@:access(pkg.sub.Type) class C {}\n'));
	}

	/** A number or a bool is a simple argument. */
	@:pin('control')
	@:killer('M-META-FIT-ARG-WEIGHT-OVER')
	public function testALiteralArgumentIsSimple(): Void {
		Assert.equals(
			'class C {\n\t@:priority(1) function f() {}\n\n\t@:keep(true) var b:Bool;\n}\n',
			fit('class C {\n\t@:priority(1) function f() {}\n\n\t@:keep(true) var b:Bool;\n}\n')
		);
	}

	/** A comment between metadata or after the last one breaks the run as under `after`. */
	@:pin('control')
	@:killer('M-META-FIT-COMMENT-IGNORED')
	public function testACommentInTheRunBreaksItOnePerLine(): Void {
		Assert.equals(
			'class C {\n\t@:a /* c */\n\t@:b\n\tvar q:Int;\n\t@:a // c\n\t@:b\n\tvar r:Int;\n}\n',
			fit('class C {\n\t@:a /* c */ @:b var q:Int;\n\t@:a // c\n\t@:b var r:Int;\n}\n')
		);
	}

	/** A local var's simple metadata stays on its line; a complex one takes its own. */
	@:pin('control')
	@:killer('M-META-FIT-CHAIN-BREAKS', 'M-META-FIT-CHAIN-UNWIRED')
	public function testALocalVarKeepsOneSimpleMetadataOnItsLine(): Void {
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t@:nullSafety(Off) var x = 1;\n\t\t@:build(x, y)\n\t\tvar y = 1;\n\t}\n}\n',
			fit('class C {\n\tfunction f() {\n\t\t@:nullSafety(Off) var x = 1;\n\t\t@:build(x, y) var y = 1;\n\t}\n}\n')
		);
	}

	/** A comment between a lone simple metadata and its declaration keeps both on lines of their own, as under `after`. */
	@:pin('control')
	@:killer('M-META-FIT-GAP-COMMENT-IGNORED')
	public function testACommentBeforeTheDeclarationBreaksALoneMetadata(): Void {
		final src: String = '@:a\n// c1\nclass X {\n\t@:a\n\t// c2\n\tfunction f() {}\n\n\t@:a\n\t/* c3 */\n\tvar v:Int;\n}\n\n'
			+ '@:a\n/* c4 */\nclass Y {}\n\nenum E {\n\t@:a\n\t// c5\n\tA;\n\t@:a\n\t/* c6 */\n\tB;\n}\n';
		Assert.equals(src, fit(src));
	}

	/** Several simple metadata of a local var share one row above it and are never joined to the var. */
	@:pin('control')
	@:killer('M-META-FIT-CHAIN-CONTEXT-DROPPED', 'M-META-FIT-CHAIN-ROW-END-MEASURED')
	public function testSeveralLocalMetadataShareARowAboveTheVar(): Void {
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t@:a @:b\n\t\tvar x = 1;\n\t\t@:a @:b\n\t\tfinal z = 3;\n\t\t@:a @:b @:c\n\t\tvar u = 6;\n'
			+ '\t}\n}\n',
			fit(
				'class C {\n\tfunction f() {\n\t\t@:a @:b var x = 1;\n\t\t@:a\n\t\t@:b\n\t\tfinal z = 3;\n\t\t@:a @:b @:c var u = 6;\n'
				+ '\t}\n}\n'
			)
		);
	}

	/** A local row of exactly the maximum width stays one row; one column more, or a complex metadata in it, is one per line. */
	@:pin('control')
	@:killer('M-META-FIT-CHAIN-ROW-UNGROUPED', 'M-META-FIT-CHAIN-COMPLEX-FORGOTTEN')
	public function testALocalRowPastTheMaximumIsOneMetadataPerLine(): Void {
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t@:a(\'${run(121)}\') @:b\n\t\tvar x = 1;\n\t\t@:a(\'${run(122)}\')\n\t\t@:b\n\t\tvar y = 2;\n'
			+ '\t\t@:a(f, g)\n\t\t@:b\n\t\tvar w = 4;\n\t}\n}\n',
			fit(
				'class C {\n\tfunction f() {\n\t\t@:a(\'${run(121)}\') @:b var x = 1;\n\t\t@:a(\'${run(122)}\') @:b var y = 2;\n'
				+ '\t\t@:a(f, g) @:b var w = 4;\n\t}\n}\n'
			)
		);
	}

	/** A chain's context ends at its var: a local inside the initializer decides its own metadata afresh. */
	@:pin('control')
	@:killer('M-META-FIT-CHAIN-TAIL-INHERITS')
	public function testALocalInsideAChainedVarDecidesItsOwnMetadata(): Void {
		Assert.equals(
			'class C {\n\tfunction f() {\n\t\t@:a @:b\n\t\tvar t = () -> {\n\t\t\t@:c var s = 1;\n\t\t};\n\t\t@:a(f, g)\n\t\t@:b\n'
			+ '\t\tvar u = () -> {\n\t\t\t@:c var s = 1;\n\t\t};\n\t}\n}\n',
			fit(
				'class C {\n\tfunction f() {\n\t\t@:a @:b var t = () -> {\n\t\t\t@:c var s = 1;\n\t\t};\n'
				+ '\t\t@:a(f, g) @:b var u = () -> {\n\t\t\t@:c var s = 1;\n\t\t};\n\t}\n}\n'
			)
		);
	}

	/** Enum constructors and anon fields answer to the same rules. */
	@:pin('control')
	@:killer('M-META-FIT-ENUM-UNWIRED', 'M-META-FIT-ANON-UNWIRED')
	public function testEnumConstructorsAndAnonFieldsFit(): Void {
		Assert.equals(
			'enum E {\n\t@:a A;\n\t@:a @:b(1) B;\n\t@:a(f())\n\t@:b C;\n}\n\ntypedef T = {\n\t@:optional var a:Int;\n\t@:a(f())\n'
			+ '\t@:b var b:Int;\n}\n',
			fit(
				'enum E {\n\t@:a A;\n\t@:a @:b(1) B;\n\t@:a(f()) @:b C;\n}\n\ntypedef T = {\n\t@:optional var a:Int;\n'
				+ '\t@:a(f()) @:b var b:Int;\n}\n'
			)
		);
	}

	/** The four keys read `fit` from a config. */
	@:pin('control')
	@:killer('M-META-FIT-UNMAPPED')
	public function testTheFitValueReachesEveryMetadataKey(): Void {
		final opt: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson(
			'{"lineEnds": {"metadataType": "fit", "metadataFunction": "fit", "metadataVar": "fit", "metadataOther": "fit"}}'
		);
		Assert.equals(MetadataLineEndPolicy.Fit, opt.metadataTypeLineEnd);
		Assert.equals(MetadataLineEndPolicy.Fit, opt.metadataFunctionLineEnd);
		Assert.equals(MetadataLineEndPolicy.Fit, opt.metadataVarLineEnd);
		Assert.equals(MetadataLineEndPolicy.Fit, opt.metadataOtherLineEnd);
	}

	/** The plain writer reads the same rules. */
	@:pin('control')
	@:killer('M-META-FIT-PLAIN-BREAKS', 'M-META-FIT-PLAIN-SHORT-UNWIRED')
	public function testThePlainWriterFits(): Void {
		Assert.equals('@:a class C {}\n', plain('@:a class C {}\n'));
		Assert.equals('@:a @:b class C {}\n', plain('@:a\n@:b class C {}\n'));
		Assert.equals('@:build(m.B.build())\n@:b class C {}\n', plain('@:build(m.B.build()) @:b class C {}\n'));
	}

	/** A second write over any fixture's output changes nothing. */
	@:pin('guard')
	public function testASecondWriteChangesNothing(): Void {
		for (src in [
			'@:nullSafety final class X {\n\t@:from public static inline function f(v:Int):Int {}\n\n\t@:xml(\'a\') public var a:Int;\n\n'
			+ '\t@:describe(\'text\') function g() {}\n}\n',
			'class X {\n\t@:from public static inline function veryLongFunctionNameToPushPastTheLimit(argumentNumberOne:Int, '
			+ 'argumentNumberTwo:String, third:Int):Int {}\n\n\t@:describe(\'${run(110)}\') function g() {}\n}\n',
			'@:xml(\'${run(119)}\') class Y0 {}\n\n@:xml(\'${run(120)}\') class Y1 {}\n',
			'@:access(a.B) @:nullSafety(Strict) abstract class C {\n\t@:describe(\'text\') @:access(pkg.Type) function g() {}\n}\n',
			'@:access(some.very.long.package.path.TypeName) @:access(another.very.long.package.path.TypeName) '
			+ '@:access(third.very.long.pkg.TypeNameLonger) class C {}\n',
			'class C {\n\t@:build(a().b()) @:a var t:Int;\n\t@:overload(function(a:Int):Void {}) function o() {}\n\n'
			+ '\t@:a(1, 2) var u:Int;\n\t@:a({x: 1}) var v:Int;\n}\n',
			'class C {\n\t@:describe(\'$$x text\') function h() {}\n}\n',
			'@:cppFileCode(\'a\nb\') class Q {}\n',
			'@:access(pkg.sub.Type) class C {}\n',
			'class C {\n\t@:priority(1) function f() {}\n\n\t@:keep(true) var b:Bool;\n}\n',
			'class C {\n\t@:a /* c */ @:b var q:Int;\n\t@:a // c\n\t@:b var r:Int;\n}\n',
			'class C {\n\tfunction f() {\n\t\t@:nullSafety(Off) var x = 1;\n\t\t@:build(x().y) var y = 1;\n\t}\n}\n',
			'@:a\n// c1\nclass X {\n\t@:a\n\t/* c2 */\n\tfunction f() {}\n}\n',
			'class C {\n\tfunction f() {\n\t\t@:a @:b var x = 1;\n\t\t@:a(\'${run(121)}\') @:b var y = 2;\n\t\t@:a(f().g) @:b var w = 4;\n'
			+ '\t}\n}\n',
			'enum E {\n\t@:a A;\n\t@:a @:b(1) B;\n}\n\ntypedef T = {\n\t@:optional var a:Int;\n\t@:a @:b var b:Int;\n}\n'
		]) {
			final once: String = fit(src);
			Assert.equals(once, fit(once));
		}
	}

	/**
	 * A call holding a container literal keeps the metadata complex; a call on any callee over plain arguments weighs as a
	 * call and rides the declaration's line.
	 */
	@:pin('control')
	@:killer('M-META-FIT-CALL-ARGS-UNCHECKED', 'M-META-FIT-CALL-COMPLEX')
	public function testACallHoldingAContainerStaysComplex(): Void {
		Assert.equals(
			'class C {\n\t@:op(a().b()) function f() {}\n\n\t@:op(a({x: 1}))\n\tfunction g() {}\n\n\t@:op(a(b, [1]))\n'
			+ '\tfunction h() {}\n}\n',
			fit(
				'class C {\n\t@:op(a().b())\n\tfunction f() {}\n\n\t@:op(a({x: 1})) function g() {}\n\n'
				+ '\t@:op(a(b, [1])) function h() {}\n}\n'
			)
		);
	}

	/** A call-bearing metadata whose declaration head alone passes the maximum keeps its own line. */
	@:pin('control')
	@:killer('M-META-FIT-ONE-GLUES')
	public function testACallMetadataPastTheMaximumTakesItsOwnLine(): Void {
		final head: String =
			'public inline function veryLongFunctionNameToPushPastTheLimit(argumentNumberOne:Int, argumentNumberTwo:String, third:Int):Int';
		Assert.equals('class C {\n\t@:op(a())\n\t$head {}\n}\n', fit('class C {\n\t@:op(a()) $head {}\n}\n'));
	}

	/** Under `None` the call-bearing metadata stays on the declaration's line, as the source has it. */
	@:pin('guard')
	public function testNoneLeavesACallMetadataWhereTheSourceHasIt(): Void {
		final opt: HxModuleWriteOptions = options();
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.None;
		final src: String = 'class C {\n\t@:op(a()) public inline function d():Void {}\n}\n';
		Assert.equals(src, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt));
	}

	/**
	 * Under a weight cap a lone call metadata joins a one-liner at the cap (3 + 2), while a pair of expression metadata (2 + 2)
	 * joins its own row and leaves the one-liner (2 + 2 + 2) its own line; a lone metadata over the cap takes its own line.
	 */
	@:pin('control')
	@:killer('M-META-WEIGHT-MEMBER-UNWIRED', 'M-META-HEAVY-FIT-KEPT', 'M-META-LAST-ROW-UNWEIGHED',
		'M-LAYOUT-WEIGHT-MEMBER-TAIL-UNFORWARDED')
	public function testAWeightCapPlacesARunByItsWeights(): Void {
		Assert.equals(
			'class C {\n\t@:op(a()) public inline function dispatch():Void\n\t\tdispatchWithFlag(false);\n\n'
			+ '\t@:listen(keys - 1) @:listen(keys - 2)\n\tprivate function key():Void\n\t\tlog.push(\'key\');\n}\n',
			capped(LISTENERS, 5)
		);
		// A call metadata beside a short one breaks after it; the short last one would weigh 2 + 2 with the one-liner.
		Assert.equals(
			'class C {\n\t@:op(a())\n\t@:listen(keys - 1)\n\tfunction f():Void\n\t\tg();\n}\n',
			capped('class C {\n\t@:op(a()) @:listen(keys - 1) function f():Void g();\n}\n', 3)
		);
		Assert.equals(
			'class C {\n\t@:op(a())\n\tfunction f():Void\n\t\tg();\n}\n', capped('class C {\n\t@:op(a()) function f():Void g();\n}\n', 4)
		);
	}

	/** Without the key every run joins as fit has it. */
	@:pin('control')
	@:killer('M-META-WEIGHT-ZERO-CAPS-ROW')
	public function testNoWeightCapJoinsAsBefore(): Void {
		Assert.equals(
			'class C {\n\t@:op(a()) public inline function dispatch():Void\n\t\tdispatchWithFlag(false);\n\n'
			+ '\t@:listen(keys - 1) @:listen(keys - 2) private function key():Void\n\t\tlog.push(\'key\');\n}\n',
			capped(LISTENERS, 0)
		);
	}

	/**
	 * A type, an enum constructor and an anon field answer to the same cap, from a broken and from a joined source alike;
	 * a module-level function weighs its expression body as a member does.
	 */
	@:pin('control')
	@:killer('M-META-WEIGHT-TYPE-UNWIRED', 'M-META-WEIGHT-ENUM-UNWIRED', 'M-META-WEIGHT-ANON-UNWIRED',
		'M-META-WEIGHT-TOPLEVEL-TAIL-UNWIRED')
	public function testTheWeightCapReachesEveryDeclarationSite(): Void {
		final src: String = '@:a(x - 1)\n@:b(y - 1)\nclass T {}\n\nenum E {\n\t@:a(x - 1)\n\t@:b(y - 1)\n\tA;\n}\n\n'
			+ 'typedef D = {\n\t@:a(x - 1)\n\t@:b(y - 1)\n\tvar a:Int;\n}\n';
		final joined: String = '@:a(x - 1) @:b(y - 1) class T {}\n\nenum E {\n\t@:a(x - 1) @:b(y - 1) A;\n}\n\n'
			+ 'typedef D = {@:a(x - 1) @:b(y - 1) var a:Int;}\n';
		Assert.equals(src, capped(src, 3));
		Assert.equals(src, capped(joined, 3));
		Assert.equals(joined, capped(src, 4));
		final fn: String = '@:a(x - 1)\n@:b(y - 1)\nfunction top():Void g();\n';
		Assert.equals('@:a(x - 1) @:b(y - 1)\nfunction top():Void\n\tg();\n', capped(fn, 5));
		Assert.equals('@:a(x - 1) @:b(y - 1) function top():Void\n\tg();\n', capped(fn, 6));
	}

	/** The plain writer weighs a run as the trivia writer does: an overweight pair breaks one metadata per line. */
	@:pin('control')
	@:killer('M-META-WEIGHT-PLAIN-UNWIRED')
	public function testThePlainWriterBreaksAnOverweightRun(): Void {
		final opt: HxModuleWriteOptions = options();
		opt.metadataInlineMaxWeight = 3;
		Assert.equals(
			'@:a(x - 1)\n@:b(y - 1)\nclass C {}\n', HxModuleWriter.write(HaxeModuleParser.parse('@:a(x - 1) @:b(y - 1) class C {}\n'), opt)
		);
	}

	/** The key reaches the writer option from a config; a config without it leaves no cap. */
	@:pin('control')
	@:killer('M-META-WEIGHT-UNMAPPED')
	public function testTheWeightKeyReachesTheWriterOption(): Void {
		Assert.equals(5, HaxeFormatConfigLoader.loadHxFormatJson('{"lineEnds": {"metadataInlineMaxWeight": 5}}').metadataInlineMaxWeight);
		Assert.equals(0, HaxeFormatConfigLoader.loadHxFormatJson('{"lineEnds": {"metadataType": "fit"}}').metadataInlineMaxWeight);
	}

	/** A second write over a capped output changes nothing. */
	@:pin('guard')
	public function testASecondCappedWriteChangesNothing(): Void {
		for (cap in [3, 5]) {
			final once: String = capped(LISTENERS, cap);
			Assert.equals(once, capped(once, cap));
		}
	}

	/** A parenthesized or postfix argument weighs as its operand: a simple argument that rides the declaration's line. */
	@:pin('control')
	@:killer('M-META-FIT-ARG-WEIGHT-OVER')
	public function testAParenOrPostfixArgumentIsSimple(): Void {
		Assert.equals(
			'class C {\n\t@:op((A)) function f() {}\n\n\t@:op(A++) function g() {}\n}\n',
			fit('class C {\n\t@:op((A))\n\tfunction f() {}\n\n\t@:op(A++)\n\tfunction g() {}\n}\n')
		);
	}

	/**
	 * A block, a `switch` or an `if` argument, at the top or under an operator, spans lines whatever it weighs: its metadata
	 * keeps a line of its own, and the argument's inner lines keep their indent.
	 */
	@:pin('control')
	@:killer('M-META-FIT-BLOCK-UNSEEN', 'M-META-FIT-IF-UNSEEN', 'M-META-FIT-OPERANDS-UNREAD')
	public function testABlockOrIfArgumentStaysOnItsOwnLine(): Void {
		Assert.equals(
			'class C {\n\t@:op({\n\t\ta;\n\t\tb;\n\t})\n\tfunction f() {}\n\n\t@:op(x + switch x {\n\t\tcase 1: 2;\n\t\tcase _: 3;\n\t})\n'
			+ '\tfunction g() {}\n\n\t@:op(if (a) b)\n\tfunction h() {}\n}\n',
			fit(
				'class C {\n\t@:op({ a; b; }) function f() {}\n\n\t@:op(x + switch x { case 1: 2; case _: 3; }) function g() {}\n\n'
				+ '\t@:op(if (a) b) function h() {}\n}\n'
			)
		);
	}

	/** The trivia writer at `Fit` under the weight cap `cap`. */
	private static function capped(src: String, cap: Int): String {
		final opt: HxModuleWriteOptions = options();
		opt.metadataInlineMaxWeight = cap;
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), opt);
	}

	/** A run of `n` letters, the filler that puts a line at a chosen width. */
	private static function run(n: Int): String {
		return [ for (_ in 0...n) 'a' ].join('');
	}

	/** The trivia writer with every metadata knob at `Fit` and the maximum at `MAX_LINE`. */
	private static function fit(src: String): String {
		return HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), options());
	}

	private static function plain(src: String): String {
		return HxModuleWriter.write(HaxeModuleParser.parse(src), options());
	}

	private static function options(): HxModuleWriteOptions {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.lineWidth = MAX_LINE;
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.Fit;
		return opt;
	}

}
