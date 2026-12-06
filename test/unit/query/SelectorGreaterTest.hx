package unit.query;

import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.query.Address;
import anyparse.query.QueryNode;
import anyparse.query.Selector;

class SelectorGreaterTest extends Test {

	@:pin('control')
	@:killer('M-SELECT-QUOTED-NAME')
	public function testSelectJsonValueContainingGreaterAndArrow(): Void {
		final src: String = '["x -> x > 0","x -> x > 1"]';
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		switch Address.resolve(tree, src, plugin, { select: 'JString="x -> x > 0"' }) {
			case Ok(_, node):
				Assert.equals('x -> x > 0', node?.name);
			case Err(message):
				Assert.fail(message);
		}
	}

	@:pin('control')
	@:killer('M-SELECT-QUOTED-PATH')
	public function testChildAfterQuotedName(): Void {
		final src: String = '{"a\\">>":{"key":"wanted"},"key":"decoy"}';
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		final tree: QueryNode = plugin.parseFile(src);
		final member: String = 'Document >> Member="a\\">>"';
		switch Address.resolve(tree, src, plugin, { select: '$member > JObject > Member:key > JString' }) {
			case Ok(_, node):
				Assert.equals('wanted', node?.name);
			case Err(message):
				Assert.fail(message);
		}
		switch Address.resolve(tree, src, plugin, { select: '$member>JString' }) {
			case Ok(_, _):
				Assert.fail('a grandchild matched a direct child step');
			case Err(message):
				Assert.stringContains('matched no nodes', message);
		}
	}

	@:pin('control')
	@:killer('M-SELECT-QUOTED-HINT')
	public function testUnquotedComparisonNamesTheQuotingForm(): Void {
		final src: String = '["x -> x > 0"]';
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		switch Address.resolve(plugin.parseFile(src), src, plugin, { select: 'JString:x -> x > 0' }) {
			case Ok(_, _):
				Assert.fail('matched an unquoted comparison');
			case Err(message):
				Assert.stringContains('Kind="value"', message);
		}
	}

	public function testQuotedBoundaries(): Void {
		Assert.equals('  ', Selector.parse('JString="  "').segments[0].name);
		Assert.equals('', Selector.parse('JString=""').segments[0].name);
		Assert.equals('>\n\r\t\\n', Selector.parse('JString=">\\n\\r\\t\\\\n"').segments[0].name);
		Assert.equals('"old"', Selector.parse('DoubleStringExpr:"old"').segments[0].name);
		Assert.equals('x="y"', Selector.parse('Member:x="y"').segments[0].name);
		Assert.raises(Selector.parse.bind('JString="x > y'));
		Assert.raises(Selector.parse.bind('JString="x > y"junk'));
		Assert.raises(Selector.parse.bind('JString="x > y" >'));
	}

	@:pin('control')
	@:killer('M-SELECT-QUOTED-HINT-NEEDS-SPLIT')
	public function testNamedPathMissOverProjectedKindsOmitsQuotingHint(): Void {
		final src: String = '{"a":{"b":1}}';
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		switch Address.resolve(plugin.parseFile(src), src, plugin, { select: 'Member:a >> Member:nope' }) {
			case Ok(_, _):
				Assert.fail('matched a name the document does not hold');
			case Err(message):
				Assert.stringContains('matched no nodes', message);
				Assert.isFalse(message.indexOf('Kind="value"') >= 0, message);
		}
	}

}
