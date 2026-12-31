package dev;

/** A line of a review: one of the two marks `slice-review` writes below the report, or a line of the report itself. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) enum ReviewLine {

	@:lead('<!-- verdict ')
	Verdict(mark: ReviewMark);

	@:lead('<!-- reviewed-tip ')
	ReviewedTip(mark: ReviewMark);

	Text(line: WholeLine);

}
