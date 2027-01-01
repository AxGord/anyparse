package unit.grammar.haxe.query;

import anyparse.grammar.haxe.query.HaxeCatchHead;
import anyparse.grammar.haxe.query.HaxeParseBack;
import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.query.QueryNode;

/**
 * `HaxeCatchHead`: which text it takes as a head, and the type a clause names (`typeAt`, as `caughtType` answers it), read from
 * its head wherever the clause stands.
 */
@:nullSafety(Strict) class HaxeCatchHeadTest extends Test {

	/** A head ends where the grammar says it does, past the parentheses its type holds, and layout and comments in it are trivia. */
	@:pin('control')
	@:killer('M-CATCH-HEAD-FIRST-CLOSE')
	public function testTheTypeIsReadFromTheWholeHead(): Void {
		Assert.equals('String', typeAfter('catch (e:String) {}')?.name);
		Assert.equals('haxe.io.Eof', typeAfter('catch(e : haxe.io.Eof) g();')?.name);
		Assert.equals('Dynamic', typeAfter('catch (\n\te:/* any ) */ Dynamic\n) {}')?.name);
		Assert.equals('String', typeAfter('catch (e: // any\n\tString) {}')?.name, 'the break that ends a line comment stays');
		Assert.notNull(typeAfter('catch (e:(Int) -> Void) {}'));
	}

	/** Layout on either side of a dot of the type path is the same path, as it is to the compiler. */
	@:pin('control')
	@:killer('M-CATCH-HEAD-PATH-LAYOUT-KEPT')
	public function testLayoutAtADotOfTheTypePathIsSkipped(): Void {
		Assert.equals('haxe.ValueException', typeAfter('catch (e:haxe .ValueException) {}')?.name);
		Assert.equals('haxe.ValueException', typeAfter('catch (e:haxe. ValueException) {}')?.name);
		Assert.equals('haxe.io.Eof', typeAfter('catch (e : haxe . io\n.\n\tEof) {}')?.name);
		Assert.isNull(typeAfter('catch (e:haxe /* c */ .ValueException) {}'), 'a comment at a dot is kept, and the grammar refuses it');
	}

	/** A source that does not parse as a whole still answers for a clause it holds whole. */
	@:pin('guard')
	public function testTheTypeIsReadInASourceThatDoesNotParse(): Void {
		Assert.equals('String', typeAfter('catch (e:String) {} } } function q(: {{{')?.name);
	}

	/** An untyped clause, and a keyword no whole head follows, name no type; nor does a grammar with no catch clause. */
	@:pin('guard')
	public function testAHeadThatNamesNoTypeAnswersNull(): Void {
		for (text in [
			'catch',
			'catch (e) {}',
			'catch () {}',
			'catch (e:String {',
			'catch\nfinal s = (b : String);',
			'catch ) (e:String)'
		]) Assert.isNull(typeAfter(text), text);
		Assert.isNull(new JsonQueryPlugin().caughtType('{"catch": "(e:String)"}', 2));
	}

	/** A text is a head only when it is one head and nothing else: no layout before it, no second clause after it. */
	@:pin('control')
	@:killer('M-CATCH-HEAD-MORE-THAN-ONE')
	public function testATextIsAHeadOnlyAsAWhole(): Void {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final heads: HaxeCatchHead = new HaxeCatchHead(plugin, new HaxeParseBack(plugin));
		Assert.equals('(e)', heads.built('(e)')?.text);
		Assert.equals('(e:Int)', heads.built('(e:Int)')?.text);
		for (text in ['', 'e:Int', ' (e:Int)', '(a:Int) {} catch (b:Int)']) Assert.isNull(heads.built(text), text);
	}

	/** The type of the clause whose keyword opens `text`, which stands behind code of its own. */
	private function typeAfter(text: String): Null<QueryNode> {
		final before: String = 'try h() ';
		return new HaxeQueryPlugin().caughtType(before + text, before.length);
	}

}
