package unit.grammar.haxe;

import anyparse.grammar.haxe.HxModuleWriteOptions;
import anyparse.grammar.haxe.format.HaxeFormatConfigLoader;
import utest.Assert;
import utest.Test;

using StringTools;

/**
 * The `;` after a statement-position `#if … #end` region that is the body of an `if` / `else` /
 * `while` / `for`, or the last statement of a block.
 *
 * A region's last branch may end unterminated (`else #if d b() #else c() #end;`), and Haxe expands
 * the region at token level, so the `;` after `#end` IS the statement's terminator: dropping it
 * emits `Missing ;` at the next statement. The writer keeps every such source `;` — after a braced
 * body too, where it is redundant and the `empty-statement` lint's to remove — and never adds one.
 */
@:nullSafety(Strict) final class HxCondEndTerminatorSliceTest extends Test {

	private static final DEFAULT: HxModuleWriteOptions = HaxeFormatConfigLoader.loadHxFormatJson('{}');

	private static final REMOVE: HxModuleWriteOptions = HxWriteOptionsKit.forkWith(edited -> {
		edited.dropSingleStmtBraces = true;
		edited.singleStmtBraceSymmetry = true;
	});

	public function new(): Void {
		super();
	}

	/** The reported shape: an `else` body that is an unterminated region. */
	@:pin('control')
	@:killer('M-TRAILOPT-KEEP-OFF')
	public function testElseBodyKeepsSemiAfterEnd(): Void {
		final src: String = wrap('if (x) a() else #if d b() #else c() #end;');
		final out: String = wrap('if (x)\n\t\t\ta()\n\t\telse\n\t\t\t#if d b() #else c() #end;');
		Assert.equals(out, HxWriteFixture.triviaWrite(src, DEFAULT));
	}

	/** The then-body slot, with no `else` to absorb the terminator. */
	@:pin('control')
	@:killer('M-TRAILOPT-KEEP-OFF')
	public function testThenBodyKeepsSemiAfterEnd(): Void {
		final src: String = wrap('if (x) #if d b() #else c() #end;');
		final out: String = wrap('if (x)\n\t\t\t#if d b() #else c() #end;');
		Assert.equals(out, HxWriteFixture.triviaWrite(src, DEFAULT));
	}

	/** The loop bodies share the slot and the meta. */
	@:pin('control')
	@:killer('M-TRAILOPT-KEEP-OFF')
	public function testLoopBodiesKeepSemiAfterEnd(): Void {
		final whileSrc: String = wrap('while (x) #if d b() #else c() #end;');
		Assert.equals(wrap('while (x)\n\t\t\t#if d b() #else c() #end;'), HxWriteFixture.triviaWrite(whileSrc, DEFAULT));
		final forSrc: String = wrap('for (i in xs) #if d b() #else c() #end;');
		Assert.equals(wrap('for (i in xs)\n\t\t\t#if d b() #else c() #end;'), HxWriteFixture.triviaWrite(forSrc, DEFAULT));
	}

	/** The tail of an `else if` chain, with an `#elseif` inside the region, under brace removal. */
	@:pin('control')
	@:killer('M-TRAILOPT-KEEP-OFF')
	public function testElseIfChainTailKeepsSemiUnderRemove(): Void {
		final src: String = wrap('if (x) a() else if (y) b() else #if d b() #elseif e a() #else c() #end;');
		final out: String = HxWriteFixture.triviaWrite(src, REMOVE);
		Assert.isTrue(out.endsWith('#else c() #end;\n\t}\n}'), 'expected `#end;` in: <$out>');
	}

	/** Source presence decides: a region whose branches carry their own `;` gains none after `#end`. */
	@:pin('control')
	@:killer('M-TRAILOPT-KEEP-PRESENCE-BLIND')
	public function testTerminatedRegionGainsNoSemi(): Void {
		final src: String = wrap('if (x) a() else #if d b(); #else c(); #end');
		final out: String = wrap('if (x)\n\t\t\ta()\n\t\telse\n\t\t\t#if d b(); #else c(); #end');
		Assert.equals(out, HxWriteFixture.triviaWrite(src, DEFAULT));
	}

	/** The redundant `;` after a braced body is kept, so under brace removal the braces stay: never `a();;`. */
	@:pin('control')
	@:killer('M-SSB-TRAILSEMI-GATE-OFF')
	public function testSemiAfterBlockKeepsBracesUnderRemove(): Void {
		final src: String = wrap('for (i in xs) { a(); };');
		Assert.equals(wrap('for (i in xs) {\n\t\t\ta();\n\t\t};'), HxWriteFixture.triviaWrite(src, REMOVE));
	}

	/** The last statement of a block: the `;` after `#end` is the block Star's trailing separator, written back. */
	@:pin('control')
	@:killer('M-TRAILSEP-KEEP-OFF')
	public function testBlockTailKeepsSemiAfterEnd(): Void {
		final fnBody: String = wrap('#if d b() #else c() #end;');
		Assert.equals(fnBody, HxWriteFixture.triviaWrite(fnBody, DEFAULT));
		final ifBlock: String = wrap('if (x) {\n\t\t\t#if d b() #else c() #end;\n\t\t}');
		Assert.equals(ifBlock, HxWriteFixture.triviaWrite(ifBlock, DEFAULT));
		final doBlock: String = wrap('do {\n\t\t\t#if d b() #else c() #end;\n\t\t} while (x);');
		Assert.equals(doBlock, HxWriteFixture.triviaWrite(doBlock, DEFAULT));
		final lambda: String = wrap('var q = () -> {\n\t\t\t#if d b() #else c() #end;\n\t\t};');
		Assert.equals(lambda, HxWriteFixture.triviaWrite(lambda, DEFAULT));
	}

	/**
	 * A trailing comment after the kept `;`: the separator is written BEFORE the comment, which
	 * would otherwise swallow it (`fmt` refused the file as dropping `// c`). Tail and mid-block.
	 */
	@:pin('control')
	@:killer('M-SEP-GLUE-OFF')
	public function testSemiAfterEndStaysBeforeTrailingComment(): Void {
		final tail: String = wrap('#if d b() #else c() #end; // c');
		Assert.equals(tail, HxWriteFixture.triviaWrite(tail, DEFAULT));
		final mid: String = wrap('#if d b() #else c() #end; // c\n\t\tx();');
		Assert.equals(mid, HxWriteFixture.triviaWrite(mid, DEFAULT));
	}

	/** Every other block tail keeps its source `;` as well (`switch … {};`), glued to the `}`. */
	@:pin('control')
	@:killer('M-TRAILSEP-KEEP-OFF')
	public function testBlockTailKeepsSemiAfterSwitch(): Void {
		final src: String = wrap('switch x {\n\t\t\tcase _:\n\t\t};');
		Assert.equals(src, HxWriteFixture.triviaWrite(src, DEFAULT));
	}

	private static function wrap(body: String): String {
		return 'class C {\n\tfunction f() {\n\t\t$body\n\t}\n}';
	}

}
