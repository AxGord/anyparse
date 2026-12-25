package unit.check;

import anyparse.check.Check;
import anyparse.check.Linter;
import anyparse.query.CachingGrammarPlugin;
import anyparse.runtime.ParseError;

/**
 * A plain run of the linter does not carry a parsed root into the next check once every projection was taken of it. Asked by
 * the count of root parses: an import map asked for under a new path needs the root, so it parses the file again exactly
 * when the root is gone.
 */
@:nullSafety(Strict) final class LinterRootReleaseTest extends Test {

	private static final SOURCE: String = 'class C {\n\tvar a: Int;\n}\n';
	private static final UNPARSEABLE: String = 'class C {';

	/** The root of a file one check took every projection of is gone when the next check runs. */
	@:pin('control')
	@:killer('M-LINT-ROOTS-NOT-RELEASED')
	public function testAPlainRunDropsARootWithNothingLeftToProject(): Void {
		Assert.equals(2, rootParses(SOURCE, [projectEveryWay, mapUnderANewPath], false));
	}

	/** A root one projection was taken of stays for the check that takes another, so a file is parsed once for all of them. */
	@:pin('control')
	@:killer('M-ROOTS-RELEASED-UNSPENT')
	public function testAPlainRunKeepsARootWithAProjectionToTake(): Void {
		Assert.equals(1, rootParses(SOURCE, [
			(plugin, source) -> plugin.parseFile(source),
			(plugin, source) -> plugin.parseFileTypeRefs(source),
			(plugin, source) -> plugin.spanTypeInfo(source),
			(plugin, source) -> plugin.importMap(source)
		], false));
	}

	/** A run told to keep its memos keeps the root: the passes of `--fix` project the same sources again. */
	@:pin('control')
	@:killer('M-LINT-KEEP-MEMOS-IGNORED')
	public function testARunThatKeepsItsMemosKeepsTheParsedRoots(): Void {
		Assert.equals(1, rootParses(SOURCE, [projectEveryWay, mapUnderANewPath], true));
	}

	/** A file that does not parse is tried once per run: the record of the failure outlives the check that met it. */
	@:pin('control')
	@:killer('M-ROOTS-RELEASE-FORGETS-FAILURES')
	public function testAPlainRunTriesAnUnparseableFileOnce(): Void {
		Assert.equals(1, rootParses(UNPARSEABLE, [projectEveryWay, projectEveryWay], false));
	}

	/** How many times a run parses `source` when each of its checks asks the plugin one of `asks`. */
	private static function rootParses(source: String, asks: Array<(CachingGrammarPlugin, String) -> Void>, keepMemos: Bool): Int {
		final plugin: CachingGrammarPlugin = new CachingGrammarPlugin(new HaxeQueryPlugin());
		final checks: Array<Check> = [ for (ask in asks) new TurnProbeRule(ask.bind(plugin, source)) ];
		Assert.same([], Linter.run([{ file: 'C.hx', source: source }], plugin, checks, null, false, null, null, keepMemos));
		return plugin.parsedRoots.parses;
	}

	/** Takes every projection of `source`, passing over a tree the grammar refuses to build as a check does. */
	private static function projectEveryWay(plugin: CachingGrammarPlugin, source: String): Void {
		for (tree in [plugin.parseFile, plugin.parseFileTypeRefs]) try tree(source) catch (exception: ParseError) {}
		plugin.spanTypeInfo(source); // noqa: unused-return-value
		plugin.importMap(source);
	}

	private static function mapUnderANewPath(plugin: CachingGrammarPlugin, source: String): Void {
		plugin.importMap(source, 'elsewhere/C.hx');
	}

}
