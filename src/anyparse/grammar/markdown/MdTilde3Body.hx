package anyparse.grammar.markdown;

/** The body of a fence of three tildes, a node of its own so that the tolerant reader gives it a span. */
@:peg @:spanCapture typedef MdTilde3Body = { final text: MdTilde3Text; }
