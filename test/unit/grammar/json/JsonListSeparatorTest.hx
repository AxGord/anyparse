package unit.grammar.json;

import anyparse.grammar.json.JsonProjection;

/** `JsonProjection.listSeparator`: the token of a JSON list is the one the JSON parser itself leaves between two items. */
@:nullSafety(Strict) final class JsonListSeparatorTest extends Test {

	@:pin('control')
	@:killer('M-JSON-LIST-SEPARATOR-HAND-SPELLED')
	public function testAListSeparatesItsItemsWithTheTokenTheGrammarWrites(): Void {
		Assert.equals(',', JsonProjection.listSeparator());
	}

}
