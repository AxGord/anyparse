package anyparse.grammar.markdown;

/** The body of a fence of three backticks, a node of its own so that the tolerant reader gives it a span. */
@:peg @:spanCapture typedef MdBacktick3Body = { final text: MdBacktick3Text; }
