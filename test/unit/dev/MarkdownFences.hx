package unit.dev;

import anyparse.grammar.markdown.MarkdownParser;

/** The one answer to "what do the fenced blocks of one language hold in a Markdown document". */
@:nullSafety(Strict) final class MarkdownFences {

	/** The text between the backtick fences of each top-level block of `markdown` whose info string names `language`. */
	public static function of(markdown: String, language: String): Array<String> {
		return [
			for (block in MarkdownParser.parse(markdown).blocks)
				switch block {
					case Fence({ code: Backtick3(code) }) if (code.info.language.name == language): code.body.text;
					case _: continue;
				}
		];
	}

}
