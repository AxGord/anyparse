package anyparse.grammar.markdown;

/** The info string of a fenced block: the rest of the opening line after the marker. */
@:peg @:spanCapture typedef MdFenceInfo = { final gap: MdGap; final language: MdLanguage; final rest: MdInfoRest; }
