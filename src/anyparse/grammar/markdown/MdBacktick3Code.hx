package anyparse.grammar.markdown;

/** The opening line and the body of a fence of three backticks. */
@:peg @:spanCapture typedef MdBacktick3Code = { final marker: MdBacktick3Marker; final info: MdFenceInfo; final body: MdBacktick3Body; }
