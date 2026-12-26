package anyparse.grammar.markdown;

/** The body of a fence of four backticks, a node of its own so that the tolerant reader gives it a span. */
@:peg @:spanCapture typedef MdBacktick4Body = { final text: MdBacktick4Text; }
