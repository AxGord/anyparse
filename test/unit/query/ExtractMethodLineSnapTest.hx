package unit.query;

import anyparse.query.CanonicalEdit.EditResult;
import anyparse.query.ExtractMethod;

/**
 * `ExtractMethod.extractMethod` reads a START column that sits in its line's leading
 * whitespace as the line's first token, the snap the other position ops make for a bare
 * line, and an END column past the line's end as the line's end: the caller never counts
 * tab columns.
 */
class ExtractMethodLineSnapTest extends Test {

	private static final SOURCE: String =
		'class A {\n\tfunction f():Void {\n\t\tfinal a:Int = 1;\n\t\ttrace(a);\n\t\ttrace(a + 1);\n\t}\n}\n';

	/** Column 1 and an over-long end column extract the range the exact columns name. */
	@:pin('control')
	@:killer('M-EXTRACT-METHOD-NO-INDENT-SNAP')
	public function testColumnOneAndPastEndColumnSnapToTheStatements(): Void {
		final exact: String = extracted(4, 3, 5, 3);
		Assert.isTrue(exact.indexOf('private function g(a:Int):Void') >= 0, exact);
		Assert.equals(exact, extracted(4, 1, 5, 200));
		Assert.equals(exact, extracted(4, 2, 5, 200));
	}

	/** A start in whitespace between two tokens of a line is not the line's indentation: it stays, and no statement starts there. */
	public function testMidLineWhitespaceStartIsNotSnapped(): Void {
		Assert.stringContains('no statement range at 3:8', extracted(3, 8, 5, 200));
	}

	private static function extracted(startLine: Int, startCol: Int, endLine: Int, endCol: Int): String {
		final plugin: HaxeQueryPlugin = new HaxeQueryPlugin();
		final result: EditResult = ExtractMethod.extractMethod(
			SOURCE, startLine, startCol, endLine, endCol, 'g', false, plugin, plugin.refShape(), null, true
		);
		return switch result {
			case Ok(text): text;
			case Err(message): 'Err: $message';
		};
	}

}
