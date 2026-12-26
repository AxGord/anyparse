package anyparse.grammar.markdown;

/** The body of a fence of four tildes, a node of its own so that the tolerant reader gives it a span. */
@:peg @:spanCapture typedef MdTilde4Body = { final text: MdTilde4Text; }
