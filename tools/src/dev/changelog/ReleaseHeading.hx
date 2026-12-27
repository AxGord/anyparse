package dev.changelog;

/** The text of the heading that opens a version's section of `CHANGELOG.md`, `1.2.3 (2026-12-31)`; no blank is skipped in it. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef ReleaseHeading = {

	final version: ReleaseVersion;

	@:lead(' (')
	@:trail(')')
	final date: ReleaseDate;

}
