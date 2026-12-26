package anyparse.grammar.markdown;

/** A fenced code block. One that nothing closes runs to the end of the document and has no `close`. */
@:peg @:spanCapture typedef MdFence = {

	final indent: MdIndent;
	final code: MdFenceCode;

	@:optional
	@:absentOnEof
	final close: Null<MdFenceClose>;

}
