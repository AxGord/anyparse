package anyparse.grammar.markdown;

/** The opening line and the body of a fence of three tildes. */
@:peg @:spanCapture typedef MdTilde3Code = { final marker: MdTilde3Marker; final info: MdFenceInfo; final body: MdTilde3Body; }
