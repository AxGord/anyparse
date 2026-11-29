package unit.query;

import anyparse.grammar.json.JsonQueryPlugin;
import anyparse.query.AddElement;
import anyparse.query.AddParam;
import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.GrammarPlugin;
import unit.check.haxe.expressions.RefusingConstructsPlugin;

using StringTools;

/**
 * The element and parameter inserts ask the grammar's `Constructs` for the token that separates a list's items; a grammar
 * that builds none gets a refusal naming it, never a `,` the op spelled itself. A list with no separator never asks.
 */
@:nullSafety(Strict)
class ListSeparatorRefusalTest extends Test {

	private static final ARRAY: String = 'class C {\n\tfunction f():Void {\n\t\tvar a = [1, 2];\n\t}\n}\n';
	private static final BLOCK: String = 'class C {\n\tfunction f():Void {\n\t\ta();\n\t\tb();\n\t}\n}\n';
	private static final METHOD: String = 'class C {\n\tfunction f(a:Int):Void {}\n}\n';
	private static final EMPTY_METHOD: String = 'class C {\n\tfunction f():Void {}\n}\n';

	/** A sibling inserted into a comma list is joined through the grammar's separator: one that builds none refuses. */
	@:pin('control')
	@:killer('M-LIST-SEPARATOR-ADD-ELEMENT-REFUSAL')
	public function testASiblingTheGrammarCannotSeparateRefusesTheInsert(): Void {
		Assert.isTrue(
			AddElement.addElement(ARRAY, 3, 12, After, '3', true, new HaxeQueryPlugin()).match(Ok(_)), 'the real grammar inserts'
		);
		assertRefused(AddElement.addElement(ARRAY, 3, 12, After, '3', true, refusingLists()));
		assertRefused(AddElement.addElement(ARRAY, 3, 12, Before, '3', true, refusingLists()));
	}

	/** An element appended to a comma list is joined through the grammar's separator: one that builds none refuses. */
	@:pin('control')
	@:killer('M-LIST-SEPARATOR-APPEND-REFUSAL')
	public function testAnAppendTheGrammarCannotSeparateRefusesTheInsert(): Void {
		Assert.isTrue(AddElement.appendElement(ARRAY, 3, 11, '3', true, new HaxeQueryPlugin()).match(Ok(_)), 'the real grammar appends');
		assertRefused(AddElement.appendElement(ARRAY, 3, 11, '3', true, refusingLists()));
	}

	/** A parameter added after another is joined through the grammar's separator: one that builds none refuses. */
	@:pin('control')
	@:killer('M-LIST-SEPARATOR-ADD-PARAM-REFUSAL')
	public function testAParameterTheGrammarCannotSeparateRefusesTheAdd(): Void {
		Assert.isTrue(AddParam.addParam(METHOD, 2, 11, 'b:Int = 0', new HaxeQueryPlugin()).match(Ok(_)), 'the real grammar adds');
		switch AddParam.addParam(METHOD, 2, 11, 'b:Int = 0', refusingLists()) {
			case Ok(_):
				Assert.fail('expected a refusal');
			case Err(message):
				Assert.isTrue(message.contains('list separator'), message);
		}
	}

	/** A list that holds no separator never asks the grammar for one: a statement block and an empty parameter list insert as before. */
	@:pin('control')
	@:killer('M-LIST-SEPARATOR-ASKED-OUTSIDE-A-LIST')
	public function testAListWithoutASeparatorNeverAsksForOne(): Void {
		Assert.isTrue(AddElement.addElement(BLOCK, 3, 3, After, 'c();', true, refusingLists()).match(Ok(_)), 'a block takes a statement');
		Assert.isTrue(
			AddParam.addParam(EMPTY_METHOD, 2, 11, 'b:Int = 0', refusingLists()).match(Ok(_)), 'a first parameter has no separator'
		);
	}

	/** A data format that builds no constructs states its separator in its shape: an element lands in its list through it. */
	@:pin('control')
	@:killer('M-LIST-SEPARATOR-SHAPE-UNREAD')
	public function testAGrammarWithoutConstructsSeparatesFromItsShape(): Void {
		final plugin: JsonQueryPlugin = new JsonQueryPlugin();
		switch AddElement.appendElement('[1, 2]\n', 1, 1, '3', true, plugin) {
			case Ok(text):
				Assert.equals(3, plugin.parseFile(text).children[0].children.length, text);
			case Err(message):
				Assert.fail(message);
		}
	}

	private static function assertRefused(result: EditResult): Void {
		switch result {
			case Ok(_):
				Assert.fail('expected a refusal');
			case Err(message):
				Assert.isTrue(message.contains('list separator'), message);
		}
	}

	private static function refusingLists(): GrammarPlugin {
		return new RefusingConstructsPlugin(c -> new RefusingConstructs(c, [], [], false, false, false, false, false, false, true));
	}

}
