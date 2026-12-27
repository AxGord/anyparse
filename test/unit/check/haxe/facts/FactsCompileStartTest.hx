package unit.check.haxe.facts;

import haxe.io.Path;

/**
 * Which files a facts compile takes for written while it ran: the moment it started is told by the clock that stamps files,
 * so a file stamped in the very tick the compile started in is one of them, and a file stamped before it is not.
 */
@:nullSafety(Strict) final class FactsCompileStartTest extends Test {

	/** A build macro that gives its class's file the stamp of the facts file, once the facts compile has one. */
	private static final STAMP: String = 'import haxe.macro.Context;
class Stamp {
	public static macro function build():Array<haxe.macro.Expr.Field> {
		final pos = Context.currentPos();
		for (arg in Sys.args()) if (arg.indexOf("TypedFactsMacro.run") >= 0)
			switch Context.parse(arg, pos).expr {
				case ECall(_, [{expr: EConst(CString(facts))}]): Sys.command("touch", ["-r", facts, Context.getPosInfos(pos).file]);
				case _:
			}
		return null;
	}
}
';

	@:pin('control')
	@:killer('M-FACTS-START-BY-CLOCK')
	public function testAFileStampedInTheTickTheCompileStartedInIsStale(): Void {
		if (Sys.systemName() == 'Windows') {
			Assert.pass('no `touch` to copy a stamp with');
			return;
		}
		final dir: String = CliFixture.writeTree('facts_start', [
			{ name: 'Main.hx', source: '@:build(Stamp.build())\nclass Main { static function main() { trace(Other.x()); } }\n' },
			{ name: 'Other.hx', source: 'class Other { public static function x():Int { return 1; } }\n' },
			{ name: 'Stamp.hx', source: STAMP },
			{ name: 'build.hxml', source: '-cp .\n-main Main\n--js out.js\n' }
		]);
		final facts: Null<CompilerFacts> = TypedFactsProbe.probeAll([{ hxml: 'build.hxml', dir: dir, defines: [] }]);
		final main: String = Path.join([dir, 'Main.hx']);
		final other: String = Path.join([dir, 'Other.hx']);
		Assert.isTrue(facts?.compiled(main) ?? false, 'the compile typed the file');
		Assert.isNull(facts == null ? null : facts.sourceOf(facts.keyOf(main)), 'facts of a file stamped at the start answered');
		Assert.notNull(facts == null ? null : facts.sourceOf(facts.keyOf(other)), 'a file stamped before the start lost its facts');
		CliFixture.removeDir(dir);
	}

}
