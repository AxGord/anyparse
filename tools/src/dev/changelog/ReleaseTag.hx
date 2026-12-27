package dev.changelog;

/** The name of the tag that releases a version, `v1.2.3`. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef ReleaseTag = {

	@:lead('v')
	final version: ReleaseVersion;

}
