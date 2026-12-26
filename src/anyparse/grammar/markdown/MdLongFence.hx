package anyparse.grammar.markdown;

/** A fenced block whose marker is longer than `MdFenceCode` types, whole: only a backreference can match its close. */
@:re(' {0,3}(?:(`{5,})(?![^\\r\\n]*`)(?:[\\s\\S]*?(?:\\r\\n?|\\n) {0,3}\\1`*[ \\t]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ '|[\\s\\S]*)|(~{5,})(?:[\\s\\S]*?(?:\\r\\n?|\\n) {0,3}\\2~*[ \\t]*'
	+ anyparse.grammar.markdown.MdLineEnd
	+ '|[\\s\\S]*))')
@:rawString abstract MdLongFence(String) from String to String {}
