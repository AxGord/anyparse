package anyparse.query;

import anyparse.check.common.unused.StaticReflectionReach;
import anyparse.check.scan.ReflectionScan;
import anyparse.query.ScopeFiles.ScopeParse;

/**
 * The one answer to "what does the proof that a type is unreferenced read of its scope that no candidate type changes":
 * the parse, the symbol index and the reflection reach of one file set, each read on the first ask and kept.
 *
 * A caller that proves several types hands ONE scope to every proof. It answers for the sources the files held when it
 * was asked, so it belongs to a single `run` over them and never outlives it.
 */
@:nullSafety(Strict) final class SafeDeleteScope {

	/** The run's grammar plugin; it must be the caching one, so a node found here is the node an edit cuts. */
	public final plugin: GrammarPlugin;

	/** Every file parsed, or the refusal naming those that do not parse. */
	public final parse: () -> ScopeParse;

	/** The symbol index the scope resolves with: the run's resolution index, else one over the files. */
	public final index: () -> Null<SymbolIndex>;

	/** Where a string, a class value or a macro of the project reaches a type; null when the grammar cannot answer it. */
	public final reflectionReach: () -> Null<StaticReflectionReach>;

	public function new(files: Array<{ file: String, source: String }>, plugin: GrammarPlugin) {
		this.plugin = plugin;
		parse = once(ScopeFiles.parseScope.bind(files, plugin, 'safe-delete'));
		index = IndexScope.lazySymbolIndex(files, plugin);
		reflectionReach = once(() -> StaticReflectionReach.build(files, plugin, ReflectionScan.reflectionSurface(files, plugin)));
	}

	/** `build`, run on the first call; its value, a null one included, answers every later call. */
	private static function once<T>(build: () -> T): () -> T {
		var kept: Null<{ value: T }> = null;
		return () -> {
			final held: { value: T } = kept ?? { value: build() };
			kept = held;
			return held.value;
		};
	}

}
