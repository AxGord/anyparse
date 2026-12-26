package anyparse.grammar.markdown;

/** An ATX heading line, `## Text ##`. */
@:peg @:spanCapture typedef MdHeading = {
	final indent: MdIndent;
	final marker: MdHeadingMarker;
	final gap: MdGap;
	final text: MdHeadingText;
	final tail: MdHeadingTail;
}
