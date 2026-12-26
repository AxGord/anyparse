package unit.grammar.markdown;

import anyparse.grammar.markdown.MdBlock;
import anyparse.grammar.markdown.MdDocument;

/** The one answer to "how does a Markdown test read a source, assert that it is written back byte for byte, and name its blocks". */
@:nullSafety(Strict) final class MarkdownAssertions {

	/** The blocks of `source`, one line each: the kind, then the parts a reader asks for. */
	public static function outline(source: String): Array<String> {
		return roundTrip(source).map(describe);
	}

	/** The blocks of `source`, after the writer gave the source back. */
	public static function roundTrip(source: String, ?label: String): Array<MdBlock> {
		final document: MdDocument = MarkdownParser.parse(source);
		Assert.isTrue(
			MarkdownWriter.write(document, MarkdownFormat.WRITE_OPTIONS) == source, label ?? 'written otherwise than read: $source'
		);
		return document.blocks;
	}

	private static function describe(block: MdBlock): String {
		return switch block {
			case Blank(_): 'blank';
			case Heading(heading): 'h${heading.marker.level}[${heading.text}]';
			case Fence(fence):
				final code: String = switch fence.code {
					case Backtick3(code): 'backtick3 ${code.info.language.name}[${code.body.text}]';
					case Backtick4(code): 'backtick4 ${code.info.language.name}[${code.body.text}]';
					case Tilde3(code): 'tilde3 ${code.info.language.name}[${code.body.text}]';
					case Tilde4(code): 'tilde4 ${code.info.language.name}[${code.body.text}]';
				};
				fence.close == null ? '$code open' : code;
			case LongFence(text): 'long[$text]';
			case Break(_): 'break';
			case Paragraph(paragraph):
				final lines: String = [paragraph.first].concat(paragraph.rest).join('');
				(paragraph.underline: String) == '' ? 'text[$lines]' : 'text[$lines] underlined';
		};
	}

}
