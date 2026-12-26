package anyparse.grammar.markdown;

/** The opening line and the body of a fence of four tildes. */
@:peg @:spanCapture typedef MdTilde4Code = { final marker: MdTilde4Marker; final info: MdFenceInfo; final body: MdTilde4Body; }
