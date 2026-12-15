package anyparse.grammar.shell;

import anyparse.runtime.DeferredBodies.DeferredBatch;

/** The physical line break and heredocs it starts, in declaration order. */
@:drainDeferred('(?:#[^\\n]*(?:\\n|$)|\\r?\\n)', '([^\\n]*?)(?:\\r?\\n|$)', 'recoverEof')
@:forward(raw, span, bodies)
abstract ShellLineBreak(DeferredBatch)
	from DeferredBatch to DeferredBatch {

	/** A continued record fragment retains paired backslashes and drops the unpaired backslash and line break. */
	public static inline final CONTINUED_RECORD: String = '((?:[^\\n]*?[^\\\\\\n])?(?:\\\\\\\\)*)\\\\\\r?\\n';

}
