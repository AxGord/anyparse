package anyparse.grammar.markdown;

/** The language of a fenced block, a node of its own so that the tolerant reader gives it a span. */
@:peg @:spanCapture typedef MdLanguage = { final name: MdLanguageName; }
