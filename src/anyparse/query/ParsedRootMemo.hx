package anyparse.query;

import anyparse.ds.Bits;

/**
 * The one answer to "which parsed roots does this run hold, and until when": `CachingGrammarPlugin`'s memo of the root value
 * a grammar parsed a source to, from which it takes each `RootProjection` into a memo of its own.
 *
 * A root every projection was taken of has nothing left for those memos, so a plain lint drops it (`release`);
 * `CachingGrammarPlugin.declarationsOf` reads a held root too, and falls back to a declarations-only parse when it is gone.
 * A root with a projection still to take stays: a second parse costs time, and what is projected from it shares nothing with
 * the projections of the first, so the heap would hold twice what they share. Instance state of one run, like every memo of
 * its owner.
 */
@:nullSafety(Strict) final class ParsedRootMemo<T> {

	/** How many times a source was parsed to its root: once per distinct source while its root is held. */
	public var parses(default, null): Int = 0;

	/** The root per source; null records a source that does not parse, so reads go through `exists`, not a null test. */
	private final _roots: Map<String, Null<T>> = [];

	/** The projections taken of each source, kept past its root: their results are in the owner's memos. */
	private final _taken: Map<String, Bits<RootProjection>> = [];

	public function new() {}

	/**
	 * The root of `source` to take `projection` of, by `parse` when it is not held; null when the source does not parse, which
	 * is not tried again.
	 */
	public function of(source: String, projection: RootProjection, parse: (String) -> Null<T>): Null<T> {
		final taken: Bits<RootProjection> = _taken[source] ?? new Bits<RootProjection>();
		_taken[source] = taken | projection;
		if (!_roots.exists(source)) {
			_roots[source] = parse(source);
			parses++;
		}
		return _roots[source];
	}

	/** The root of `source` when it is held, null otherwise: asks for no parse. */
	public function held(source: String): Null<T> {
		return _roots[source];
	}

	/**
	 * Drop every root each projection was taken of. The null of a source that does not parse stays: it is the only record of
	 * that failure, and without it every later question would try the file again.
	 */
	public function release(): Void {
		for (source in [ for (source => root in _roots) if (root != null && spent(source)) source ]) _roots.remove(source);
	}

	/** Drop all that is known of `source`: its root, or the record of its failure, and the projections taken. */
	public function forget(source: String): Void {
		_roots.remove(source);
		_taken.remove(source);
	}

	/** `forget` every source that is not a key of `keep`. */
	public function retain(keep: Map<String, Bool>): Void {
		for (source in [ for (source in _taken.keys()) if (!keep.exists(source)) source ]) forget(source);
	}

	/** Whether every projection was taken of `source`. */
	private function spent(source: String): Bool {
		final taken: Null<Bits<RootProjection>> = _taken[source];
		return taken != null && (~taken).isEmpty();
	}

}
