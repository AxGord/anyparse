package unit.query;

import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.query.DeclaredSortedLists;
import anyparse.query.GrammarPlugin;
import haxe.ds.Either;

/** `DeclaredSortedLists`: a list is re-sorted only when the grammar can write it back in the layout it had. */
@:nullSafety(Strict) class DeclaredSortedListsTest extends Test {

	/** A grammar that builds no constructs cannot lay an array out: its list is refused, not reported fine. */
	@:pin('control')
	@:killer('M-SORTEDLISTS-NO-CONSTRUCTS')
	public function testAGrammarThatBuildsNoConstructsRefusesTheList(): Void {
		Assert.stringContains('builds no constructs', refusal(new JsonQueryPlugin(), '1', '2'));
	}

	/** A part whose separators hold a comment is refused: the comment would be dropped or land on another entry. */
	@:pin('control')
	@:killer('M-SORTEDLISTS-LAYOUT-REFUSED')
	public function testAPartWhoseLayoutCannotBeReproducedIsRefused(): Void {
		final head: String = 'class Reg {\n\tpublic static final ALL: Array<String> = [\n\t\t';
		final tail: String = "'pkg.B'\n\t];\n}\n";
		final message: String = refusal(
			new HaxeQueryPlugin(), '$head\'pkg.A\', // first\n\t\t$tail', '$head\'pkg.sub.A\', // first\n\t\t$tail'
		);
		Assert.stringContains('has no layout to reproduce', message);
	}

	/**
	 * A one-element part with no separator in it takes an entry from the next part and is laid with the grammar's separator.
	 */
	@:pin('control')
	@:killer('M-LISTLAYOUT-ONE-ELEMENT-SEPARATOR')
	@:killer('M-CONSTRUCTS-ARRAYLIKE-WRITTEN-SEPARATOR')
	public function testAOneElementPartThatGainsAnEntryIsLaidWithTheGrammarsSeparator(): Void {
		final opening: String = 'class Reg {\n\tpublic static final ALL: Array<String> = ';
		final parts: Array<SortedListPart> = [
			{ file: 'Low.hx', select: 'FinalMember:ALL >> ArrayExpr' },
			{ file: 'High.hx', select: 'FinalMember:ALL >> ArrayExpr' }
		];
		final low: String = '$opening[\'pkg.A\'];\n}\n';
		final before: Map<String, String> = ['Low.hx' => low, 'High.hx' => '$opening[\'pkg.M\', \'pkg.N\'];\n}\n'];
		final after: Map<String, String> = ['Low.hx' => low, 'High.hx' => '$opening[\'pkg.M\', \'pkg.B\'];\n}\n'];
		switch DeclaredSortedLists.resort(parts, before, after, new HaxeQueryPlugin()) {
			case Right(edits):
				Assert.same(["['pkg.A','pkg.B']"], edits['Low.hx']?.map(e -> e.text));
				Assert.same(["['pkg.M']"], edits['High.hx']?.map(e -> e.text));
			case Left(message):
				Assert.fail(message);
		}
	}

	private static function refusal(plugin: GrammarPlugin, before: String, after: String): String {
		final parts: Array<SortedListPart> = [{ file: 'Reg.hx', select: 'FinalMember:ALL >> ArrayExpr' }];
		return switch DeclaredSortedLists.resort(parts, ['Reg.hx' => before], ['Reg.hx' => after], plugin) {
			case Left(message): message;
			case Right(_): 'resorted';
		};
	}

}
