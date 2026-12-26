package unit.runtime;

import anyparse.runtime.LineEnding;

/** `LineEnding` — which ending a text has, and how text written from it gets that ending back. */
@:nullSafety(Strict) class LineEndingTest extends Test {

	/** Most of the lines decide, LF on a tie; a lone `\r` counts only where no `\n` does. */
	@:pin('control')
	@:killer('M-LINE-ENDING-ANY-CRLF')
	public function testTheEndingOfMostLines(): Void {
		Assert.equals(LineEnding.CRLF, LineEnding.of('a\r\nb\r\nc\n'));
		Assert.equals(LineEnding.LF, LineEnding.of('a\r\nb\nc\n'));
		Assert.equals(LineEnding.LF, LineEnding.of('a\r\nb\n'));
		Assert.equals(LineEnding.LF, LineEnding.of('a\rb\n'));
		Assert.equals(LineEnding.CR, LineEnding.of('a\rb\r'));
		Assert.isNull(LineEnding.of('a'));
	}

	/** Every break of the text becomes the ending asked for, whatever it was. */
	public function testConvertLeavesOneEnding(): Void {
		Assert.equals('a\r\nb\r\n', LineEnding.convert('a\r\nb\n', LineEnding.CRLF));
		Assert.equals('a\nb\n', LineEnding.convert('a\r\nb\n', LineEnding.LF));
		Assert.equals('a\rb\r', LineEnding.convert('a\r\nb\n', LineEnding.CR));
		Assert.equals('a\rb\r', LineEnding.convert('a\rb\r', LineEnding.CR));
	}

	/** Text spliced into a file takes the file's ending, and a file that mixes endings is not rewritten for it. */
	@:pin('control')
	@:killer('M-LINE-ENDING-CARRY-MIXED')
	public function testCarryKeepsAMixedFileAsItStands(): Void {
		Assert.equals('a\r\nx\r\nb\r\n', LineEnding.carry('a\r\nb\r\n', 'a\r\nx\nb\r\n'));
		Assert.equals('a\nx\nb\n', LineEnding.carry('a\nb\n', 'a\nx\r\nb\n'));
		Assert.equals('a\r\nx\nb\r\nc\n', LineEnding.carry('a\r\nb\r\nc\n', 'a\r\nx\nb\r\nc\n'));
	}

	/** The writer is asked in LF. */
	@:pin('control')
	@:killer('M-LINE-ENDING-WRITER-SEES-CR')
	public function testRewriteAsksInLf(): Void {
		final asked: Array<String> = [];
		final written: Null<String> = LineEnding.rewrite('a\r\n', null, lf -> {
			asked.push(lf);
			return lf;
		});
		Assert.equals('a\r\n', written);
		Assert.same(['a\n'], asked);
	}

	/** What the writer answers takes the source's ending, or the one stated. */
	@:pin('control')
	@:killer('M-LINE-ENDING-NOT-RESTORED')
	public function testRewriteRestoresTheEnding(): Void {
		Assert.equals('a\r\n// end\r\n', LineEnding.rewrite('a\r\n', null, lf -> '$lf// end\n'));
		Assert.equals('a\n// end\n', LineEnding.rewrite('a\r\n', LineEnding.LF, lf -> '$lf// end\n'));
		Assert.equals('a\nb\n', LineEnding.rewrite('a\rb\r', LineEnding.LF, lf -> lf));
		Assert.isNull(LineEnding.rewrite('a\r\n', null, _ -> null));
	}

	/**
	 * The file a text goes into decides whether a lone `\r` is a break: in an LF or a CRLF file it is a character of a
	 * string, also in a text that holds no `\n` to compare it with.
	 */
	@:pin('control')
	@:killer('M-LINE-ENDING-LONE-CR-GUESSED')
	public function testLoneCarriageReturnIsContentOutsideACrFile(): Void {
		Assert.equals('"a\rb"', LineEnding.splicer('x\ny\n')('"a\rb"'));
		Assert.equals('"a\rb"', LineEnding.splicer('x\r\ny\r\n')('"a\rb"'));
		Assert.equals('"a\rb"\r\n', LineEnding.splicer('x\r\ny\r\n')('"a\rb"\n'));
		Assert.equals('a\rb\r', LineEnding.splicer('x\ry\r')('a\nb\r\n'));
		Assert.equals('"a\rb"', LineEnding.carry('x\n', '"a\rb"'));
		Assert.equals('"a\rb"', LineEnding.rewrite('x\r\n', null, _ -> '"a\rb"'));
	}

}
