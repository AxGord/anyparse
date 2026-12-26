package anyparse.grammar.markdown;

/** The opening line and the body of a fenced block. What closes a fence depends on its marker, so each marker has its own body. */
enum MdFenceCode {
	Backtick3(code: MdBacktick3Code);
	Backtick4(code: MdBacktick4Code);
	Tilde3(code: MdTilde3Code);
	Tilde4(code: MdTilde4Code);
}
