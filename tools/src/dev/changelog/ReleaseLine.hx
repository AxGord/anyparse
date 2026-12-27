package dev.changelog;

/** The id of a queue line that releases a version, `RELEASE-1-2-3`: the one place such a line carries its version. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef ReleaseLine = {

	@:lead('RELEASE-')
	final major: ReleaseNumber;

	@:lead('-')
	final minor: ReleaseNumber;

	@:lead('-')
	final patch: ReleaseNumber;

}
