package unit.grammar.haxe;

import anyparse.format.MetadataLineEndPolicy;
import anyparse.grammar.haxe.HaxeFormat;
import anyparse.grammar.haxe.HaxeModuleParser;
import anyparse.grammar.haxe.HaxeModuleTriviaParser;
import anyparse.grammar.haxe.HaxeModuleTriviaWriter;
import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.HxModuleWriter;
import utest.Assert;
import utest.Test;

/**
 * Under `lineEnds.metadataRunMaxWeight` a `fit` run shares a row only in the tail it joins to the declaration's line:
 * short metadata before one that takes a line of its own go one per line, whatever they weigh.
 */
class MetadataLeadingRunTest extends Test {

	private static final forceBuild: Class<HaxeModuleTriviaParser> = HaxeModuleTriviaParser;

	/** A metadata wider than the width cap, so it takes a line of its own. */
	private static final WIDE: String = '@:access(some.longer.pkg.with.many.parts.ClassName)';

	/** Four short metadata above a wide one stay one per line, from the split source and from the packed one. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LEADING-ROW')
	public function testALeadingRunStaysOnePerLine(): Void {
		final want: String = '@:timeout(1000)\n@:access(a.B)\n@:access(c.D)\n@:access(e.F)\n$WIDE\nfinal class Foo {}\n';
		final packed: String = '@:timeout(1000) @:access(a.B) @:access(c.D) @:access(e.F)\n$WIDE\nfinal class Foo {}\n';
		for (src in [want, packed]) assertLayout(want, src);
	}

	/** Two that weigh no more than the run cap go one per line as well: the row is joined to nothing. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LEADING-ROW')
	public function testALeadingPairWithinTheCapStaysOnePerLine(): Void {
		final want: String = "@:structAccess\n@:include('x')\n@:native('a::namespace::LongerThanThirtyTwoChars')\nextern class X {}\n";
		final packed: String = "@:structAccess @:include('x')\n@:native('a::namespace::LongerThanThirtyTwoChars')\nextern class X {}\n";
		for (src in [want, packed]) assertLayout(want, src);
	}

	/** A member, an enum constructor and an anon field follow the same rule as a type. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LEADING-ROW')
	public function testEveryDeclarationSiteFollowsTheRule(): Void {
		final run: String = '\t@:keep\n\t@:pure\n\t$WIDE\n';
		for (want in [
			'class C {\n$run\tfunction f():Void {}\n}\n',
			'class C {\n$run\tvar v:Int;\n}\n',
			'enum E {\n$run\tA;\n}\n',
			'typedef T = {\n$run\tvar a:Int;\n}\n'
		]) assertLayout(want, want);
	}

	/** The tail after the last wide metadata keeps its shared row and joins, while the leading pair breaks. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LEADING-ROW', 'M-META-TAIL-SHORT-DROPS-TAIL')
	public function testTheTailStillJoins(): Void {
		final want: String = '@:keep\n@:pure\n$WIDE\n@:keep @:final class T {}\n';
		final split: String = '@:keep\n@:pure\n$WIDE\n@:keep\n@:final\nclass T {}\n';
		for (src in [want, split]) assertLayout(want, src);
	}

	/** Without a run cap the leading short metadata share their row. */
	@:pin('control')
	@:killer('M-META-TAIL-SHORT-ZERO-CAPS')
	public function testWithoutARunCapTheLeadingRowIsShared(): Void {
		final split: String = '@:keep\n@:pure\n$WIDE\nclass T {}\n';
		assertLayout('@:keep @:pure\n$WIDE\nclass T {}\n', split, 0);
	}

	/** Only the elements after the last long one stay short; a run of short ones only is all tail, one closed by a long one has none. */
	@:pin('control')
	@:killer('M-META-TAIL-SHORT-DROPS-TAIL', 'M-META-TAIL-SHORT-ZERO-CAPS')
	public function testTailShortKeepsWhatFollowsTheLastLongOne(): Void {
		Assert.same([false, false, false, true, true], MetadataLineEndPolicy.tailShort([true, true, false, true, true], 2));
		Assert.same([true, true], MetadataLineEndPolicy.tailShort([true, true], 2), 'all short');
		Assert.same([false, false, false], MetadataLineEndPolicy.tailShort([true, true, false], 2), 'a long one last');
		Assert.same([true, true, false], MetadataLineEndPolicy.tailShort([true, true, false], 0), 'no cap');
	}

	/** The plain writer breaks the leading row and keeps the tail's as the trivia one does. */
	@:pin('control')
	@:killer('M-META-RUN-CAP-LEADING-ROW', 'M-META-TAIL-SHORT-DROPS-TAIL')
	public function testThePlainWriterFollowsTheRule(): Void {
		final src: String = '@:keep @:pure\n$WIDE\n@:keep @:final class T {}\n';
		Assert.equals('@:keep\n@:pure\n$WIDE\n@:keep @:final class T {}\n', HxModuleWriter.write(HaxeModuleParser.parse(src), options(2)));
	}

	/** The trivia writer lays `src` out as `want` under `options(runMax)`. */
	private static function assertLayout(want: String, src: String, runMax: Int = 2): Void {
		Assert.equals(want, HaxeModuleTriviaWriter.write(HaxeModuleTriviaParser.parse(src), options(runMax)));
	}

	/** `fit` on every site, width 32, line weight 5 and the run cap `runMax`. */
	private static function options(runMax: Int): HxModuleWriteOptions {
		final opt: HxModuleWriteOptions = new HxModuleWriteOptions(HaxeFormat.instance.defaultWriteOptions);
		opt.metadataTypeLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataFunctionLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataVarLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataOtherLineEnd = MetadataLineEndPolicy.Fit;
		opt.metadataInlineMaxLength = 32;
		opt.metadataInlineMaxWeight = 5;
		opt.metadataRunMaxWeight = runMax;
		return opt;
	}

}
