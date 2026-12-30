package unit.grammar.markdown;

import anyparse.runtime.Span;
import unit.grammar.markdown.MarkdownAssertions.outline;
import unit.grammar.markdown.MarkdownAssertions.roundTrip;

/** The line-based blocks of the Markdown grammar: which line opens which block, where a fence ends, and that nothing is lost. */
@:nullSafety(Strict) final class MarkdownBlockTest extends Test {

	@:pin('control')
	@:killer('M-MARKDOWN-HEADING-KEEPS-CLOSING-RUN')
	public function testHeadingHasLevelAndTextWithoutItsClosingRun(): Void {
		Assert.same(
			['h1[One]', 'h2[Two ## x]', 'h6[Six]', 'h3[tail#]', 'h1[]', 'h2[]'],
			outline('# One\n   ##\tTwo ## x ##  \n###### Six\n### tail#\n#\n## ##')
		);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-HEADING-NEEDS-NO-BLANK')
	public function testHashRunWithoutBlankIsText(): Void {
		Assert.same(['text[#x\n####### seven\n]'], outline('#x\n####### seven\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-INDENT-UNBOUNDED')
	public function testHeadingIndentedByFourIsText(): Void {
		Assert.same(['text[    # code\n]', 'h1[head]'], outline('    # code\n   # head\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-HEADING-JOINS-PARAGRAPH')
	public function testTypedBlocksInterruptParagraph(): Void {
		Assert.same([
			'text[a\nb\n]',
			'h2[c]',
			'text[d\n]',
			'backtick3 []',
			'text[e\n]',
			'break',
			'text[f\n]',
			'blank',
			'text[g]'
		], outline('a\nb\n## c\nd\n```\n```\ne\n***\nf\n \t\ng'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-FENCE-LOST')
	public function testHeadingInsideFenceIsBody(): Void {
		Assert.same(['backtick3 sh[## not a heading\n\n---\n]', 'h2[real]'], outline('```sh\n## not a heading\n\n---\n```\n## real\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-FENCE-CLOSED-BY-SHORTER')
	public function testFenceClosesOnItsOwnCharacterAndLength(): Void {
		Assert.same(
			['backtick4 md[```\nx\n```\n]', 'backtick3 [~~~\n]', 'text[y\n]'], outline('````md\n```\nx\n```\n````\n```\n~~~\n`````\ny\n')
		);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-TILDE-CLOSED-BY-BACKTICKS')
	public function testTildeFences(): Void {
		Assert.same(
			['tilde3 a`b[```\n]', 'tilde4 hx[~~~\n]', 'break'], outline('~~~ a`b rest ~\n```\n~~~\n~~~~hx\n~~~\n   ~~~~~ \n* * *\n')
		);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-FENCE-CLOSE-WITH-INFO')
	public function testLineWithMoreThanMarkerDoesNotClose(): Void {
		Assert.same(['backtick3 [``` x\n    ```\n]'], outline('```\n``` x\n    ```\n```\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-FENCE-NEEDS-CLOSE')
	public function testUnclosedFenceRunsToTheEnd(): Void {
		Assert.same(['backtick3 [# a\n\nb] open'], outline('```\n# a\n\nb'));
		Assert.same(['tilde4 [~~~\n] open'], outline('~~~~\n~~~\n'));
		Assert.same(['backtick3 hx[] open'], outline('```hx'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-INFO-TAKES-BACKTICK')
	public function testBacktickInInfoOpensNoFence(): Void {
		Assert.same(['text[``` a`b\nc]'], outline('``` a`b\nc'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-LONG-FENCE-CLOSED-BY-SHORTER')
	public function testLongFenceIsOneOpaqueBlock(): Void {
		Assert.same(
			['long[``````md\n`````\n## x\n```````\n]', 'h2[y]', 'long[~~~~~\n~~~~\n# z]'],
			outline('``````md\n`````\n## x\n```````\n## y\n~~~~~\n~~~~\n# z')
		);
		Assert.same(['long[`````\n`````\n]', 'long[~~~~~ `\n~~~~~~]'], outline('`````\n`````\n~~~~~ `\n~~~~~~'));
		Assert.same(['text[````` a`b\nc]'], outline('````` a`b\nc'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-UNDERLINE-IS-BREAK')
	public function testDashRunUnderTextUnderlinesIt(): Void {
		Assert.same(['text[a\n] underlined', 'break', 'text[b\n]', 'break'], outline('a\n---\n---\nb\n- - -\n'));
		Assert.same(['text[- a\n] underlined'], outline('- a\n---\n'));
		Assert.same(['text[> q\n] underlined', 'text[    code\n] underlined'], outline('> q\n---\n    code\n---\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-WRITER-ADDS-FINAL-NEWLINE')
	public function testEveryByteIsWrittenBack(): Void {
		final sources: Array<String> = [
			'',
			' \t',
			'\n\n\n',
			'no final newline',
			'trailing blanks  \t \n\ttab indent \n',
			'# crlf #\r\n\r\n```hx x\r\nbody \r\n```  \r\ntext\r\n',
			'lone\rcarriage\r\r# return\r',
			'- item\n  1. nested\n\n      code\n> quote\n\n| a | b |\n| - | - |\n<div>\n  x\n</div>\n',
			'Überschrift é 漢字\n===\n'
		];
		for (source in sources) roundTrip(source);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-LANGUAGE-TAKES-INFO')
	public function testSpanReaderGivesLanguageAndBody(): Void {
		final source: String = 'é\n\n  ```haxe  title="x"\n\tvar a;\n\n  ```\n~~~\nplain';
		inline function slice(span: Span): String {
			return source.substring(span.from, span.to);
		}
		final found: Array<String> = [];
		for (block in MarkdownSpanParser.parse(source).blocks) switch block {
			case Fence(fence, span):
				found.push(slice(span));
				switch fence.code {
					case Backtick3(code, _):
						found.push(slice(code.info.language._span));
						found.push(slice(code.body._span));
					case Tilde3(code, _):
						found.push(slice(code.info.language._span));
						found.push(slice(code.body._span));
					case _: Assert.fail('a fence of three was expected');
				}
			case _:
		}
		Assert.same([
			'  ```haxe  title="x"\n\tvar a;\n\n  ```\n',
			'haxe',
			'\tvar a;\n\n',
			'~~~\nplain',
			'',
			'plain'
		], found);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-HEADING-LOST')
	public function testSpanReaderGivesHeadings(): Void {
		final source: String = 'intro\n## 1.2.0\n- fix\n\n```\n## no\n```\n## 1.1.0 ##\n';
		final found: Array<String> = [
			for (block in MarkdownSpanParser.parse(source).blocks)
				switch block {
					case Heading(heading, span): '${heading.marker.level} ${heading.text} ${source.substring(span.from, span.to)}';
					case _: continue;
				}
		];
		Assert.same(['2 1.2.0 ## 1.2.0\n', '2 1.1.0 ## 1.1.0 ##\n'], found);
	}

	@:pin('control')
	@:killer('M-MARKDOWN-HEADING-LEVEL-FIXED')
	public function testHeadingLevelIsItsMarkersLength(): Void {
		Assert.same(['h1[a]', 'h2[a]', 'h3[a]', 'h4[a]', 'h5[a]', 'h6[a]'], outline('# a\n## a\n### a\n#### a\n##### a\n###### a\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-BREAK-OF-TWO')
	public function testShortDashRunAndEqualsRunStayText(): Void {
		Assert.same(['text[a\n--\nb\n]'], outline('a\n--\nb\n'));
		Assert.same(['text[a\n===\nb\n]'], outline('a\n===\nb\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-BREAK-LOSES-UNDERSCORES')
	public function testThematicBreakOfEachCharacter(): Void {
		Assert.same(['break', 'break', 'break', 'text[*-_\n]'], outline('_ _ _\n---\n  ***** \n*-_\n'));
	}

	@:pin('control')
	@:killer('M-MARKDOWN-LONE-CR-ENDS-NO-LINE')
	public function testCarriageReturnsEndLines(): Void {
		Assert.same(['h1[a]', 'h2[b]', 'h2[c]'], outline('# a\r## b\r\n## c\n'));
		Assert.same(['backtick3 sh[x\r\n]', 'h1[d]'], outline('```sh\r\nx\r\n```\r\n# d'));
	}

}
