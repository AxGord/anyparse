package anyparse.grammar.markdown;

/** The opening line and the body of a fence of four backticks. */
@:peg @:spanCapture typedef MdBacktick4Code = { final marker: MdBacktick4Marker; final info: MdFenceInfo; final body: MdBacktick4Body; }
