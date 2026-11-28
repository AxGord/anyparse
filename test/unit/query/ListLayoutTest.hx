package unit.query;

import anyparse.query.ListLayout;
import anyparse.query.QueryNode;

using anyparse.util.Arrays;

/** A source and the list node in it. */
private typedef Listing = { final source: String; final list: QueryNode; }

/** `ListLayout`: a list is written again with other elements in the layout the source gave it, or not at all. */
@:nullSafety(Strict)
class ListLayoutTest extends Test {

	/** A wrapped list keeps its opening, its indent and its closing whatever the element count. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-CLOSING-DROPPED')
	public function testAWrappedListKeepsItsOpeningIndentAndClosing(): Void {
		final source: Listing = listIn("[\n\t\t'a',\n\t\t'b'\n\t]");
		Assert.equals("[\n\t\t'x',\n\t\t'y',\n\t\t'z'\n\t]", relaid(source, ["'x'", "'y'", "'z'"]));
		Assert.equals("[\n\t\t'x'\n\t]", relaid(source, ["'x'"]));
	}

	/** A packed list stays packed, and a trailing separator stays where it was. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-OPENING-DROPPED')
	public function testAPackedListStaysPackedAndATrailingSeparatorStays(): Void {
		Assert.equals("['x', 'y', 'z']", relaid(listIn("['a', 'b']"), ["'x'", "'y'", "'z'"]));
		Assert.equals("[\n\t\t'x',\n\t\t'y',\n\t]", relaid(listIn("[\n\t\t'a',\n\t\t'b',\n\t]"), ["'x'", "'y'"]));
	}

	/** Elements are joined by the narrowest separator the list keeps: a blank line around a wrapped element is not carried. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-NARROWEST')
	public function testTheNarrowestSeparatorJoinsTheElements(): Void {
		Assert.equals("[\n\t'x',\n\t'y'\n]", relaid(listIn("[\n\t'a',\n\n\t'b',\n\t'c'\n]"), ["'x'", "'y'"]));
	}

	/** A comment among the elements is neither dropped nor moved: the list is refused. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-COMMENT-OK')
	public function testACommentAmongTheElementsRefusesTheList(): Void {
		Assert.isNull(relaid(listIn("[\n\t'a', // first\n\t'b'\n]"), ["'x'", "'y'"]));
		Assert.isNull(relaid(listIn("[\n\t/* lead */ 'a',\n\t'b'\n]"), ["'x'", "'y'"]));
	}

	/** A one-element list grows only when it shows a separator to copy, and nothing is laid out of no element. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-ONE-ELEMENT-SEPARATOR')
	public function testAOneElementListTakesTheSeparatorTheGrammarWrites(): Void {
		Assert.equals("['x','y']", relaid(listIn("['a']"), ["'x'", "'y'"]));
		Assert.equals("[\n\t'x',\n\t'y'\n]", relaid(listIn("[\n\t'a'\n]"), ["'x'", "'y'"]));
		Assert.equals("[\n\t'x',\n\t'y',\n]", relaid(listIn("[\n\t'a',\n]"), ["'x'", "'y'"]));
		Assert.isNull(relaid(listIn("['a', 'b']"), []));
	}

	/** A one-element list with no separator shown and none written has nothing to join the elements with. */
	@:pin('control')
	@:killer('M-LISTLAYOUT-NO-SEPARATOR-KNOWN')
	public function testAOneElementListWithNoSeparatorKnownIsRefused(): Void {
		final listing: Listing = listIn("['a']");
		Assert.isNull(ListLayout.relaid(listing.source, listing.list, ["'x'", "'y'"], null));
	}

	private static function listIn(array: String): Listing {
		final source: String = 'class A {\n\tstatic final X = $array;\n}\n';
		final list: Null<QueryNode> = find(new HaxeQueryPlugin().parseFile(source));
		if (list == null) throw 'no array literal in $source';
		final found: QueryNode = list;
		return { source: source, list: found };
	}

	private static function find(node: QueryNode): Null<QueryNode> {
		return node.kind == 'ArrayExpr' ? node : node.children.findMap(find);
	}

	private static function relaid(at: Listing, items: Array<String>): Null<String> {
		return ListLayout.relaid(at.source, at.list, items, ',');
	}

}
