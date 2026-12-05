package unit.macro;

import anyparse.macro.RegexScanReader;
import anyparse.macro.ScanNode;

/** What `RegexScanReader` reads an escaped character as: a punctuation escape is its one code, any other unknown escape refuses. */
@:nullSafety(Strict) final class RegexScanReaderTest extends Test {

	/** An escaped punctuation character reads as the single code it stands for. */
	@:pin('control')
	@:killer('M-SCAN-ESCAPED-PUNCT-REFUSED')
	public function testAnEscapedPunctuationReadsAsItsOneCode(): Void {
		Assert.equals('.'.code, soleCodeOf('\\.'));
		Assert.equals('-'.code, soleCodeOf('\\-'));
		Assert.equals('~'.code, soleCodeOf('\\~'));
	}

	/** An escaped letter or digit the reader does not know refuses the pattern rather than reading as that character. */
	@:pin('control')
	@:killer('M-SCAN-ESCAPED-WORD-CHAR-READ')
	public function testAnUnknownEscapedLetterOrDigitRefuses(): Void {
		Assert.isNull(RegexScanReader.read('\\q'));
		Assert.isNull(RegexScanReader.read('\\7'));
	}

	/** The one code a pattern reads as, or -1 when it refuses or reads as anything but one character set. */
	private static function soleCodeOf(pattern: String): Int {
		final node: Null<ScanNode> = RegexScanReader.read(pattern);
		return switch node {
			case Chars(set): set.soleCode();
			case _: -1;
		};
	}

}
