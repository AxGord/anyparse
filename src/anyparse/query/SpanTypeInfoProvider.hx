package anyparse.query;

/**
 * The six span-indexed type-info maps a `SpanTypeInfoProvider` derives from ONE
 * parse of a source. Each field is exactly the map the like-named
 * `TypeInfoProvider` accessor returns; bundling them lets a caching decorator
 * compute a file's six maps from a single span-parse instead of six.
 */
typedef SpanTypeInfo = {

	final declaredTypes: Map<Int, String>;
	final returnTypes: Map<Int, String>;
	final propertyAccessors: Map<Int, Bool>;
	final propertyWriteAccessors: Map<Int, Bool>;

	/** The accessor-clause identifiers, keyed like `propertyAccessors` — the `TypeInfoProvider.accessorClauses` map. */
	final accessorClauses: Map<Int, AccessorClause>;

	final declaredTypeSources: Map<Int, String>;
	final castTargetSources: Map<Int, String>;
	final typeParamNames: Map<Int, Array<String>>;

	/**
	 * The bounds of the type parameters `typeParamNames` lists, keyed the same way and then by parameter name: the verbatim
	 * source of each bound in written order (`<W:A & B>` -> `W` -> `['A', 'B']`). An unbounded parameter is absent. Only the
	 * batched bundle carries it — no `TypeInfoProvider` accessor mirrors it, so a non-batching plugin answers none.
	 */
	final typeParamConstraints: Map<Int, Map<String, Array<String>>>;

	/**
	 * The default types of the type parameters `typeParamNames` lists, keyed the same way and then by parameter name: the
	 * verbatim source of each default (`<T = Int>` -> `T` -> `Int`). A parameter without one is absent. Like
	 * `typeParamConstraints`, only the batched bundle carries it.
	 */
	final typeParamDefaults: Map<Int, Map<String, String>>;

	/**
	 * The verbatim source of each function's written return type, keyed like `returnTypes` (the node carrying the
	 * `returnType` field) — every type the grammar reads there, a function or a structure type included, which `returnTypes`
	 * reduces to a nominal or leaves out. A function written with no return type is absent: a type parameter's bound, which
	 * the query tree flattens beside it, is never read as one. Like `typeParamConstraints`, only the batched bundle carries it.
	 */
	final returnTypeSources: Map<Int, String>;

};

/**
 * Optional batched capability a `GrammarPlugin` may ALSO implement alongside
 * `TypeInfoProvider`: it returns the six span-indexed type-info maps from ONE
 * parse of a source, where the per-map `TypeInfoProvider` accessors each re-parse
 * independently. A caching decorator uses it to memoize a file's six maps at the
 * cost of a single span-parse; a plugin that does not implement it just keeps the
 * per-map accessors. Separated from `TypeInfoProvider` so the two capabilities are
 * independently optional and a plugin can opt into the batched form on its own.
 */
@:nullSafety(Strict)
interface SpanTypeInfoProvider {

	/**
	 * The six span-indexed maps (`declaredTypes` / `returnTypes` / `propertyAccessors` /
	 * `propertyWriteAccessors` / `declaredTypeSources` / `castTargetSources`) computed in
	 * one parse. Each map is byte-for-byte the like-named `TypeInfoProvider`
	 * accessor's result.
	 */
	public function spanTypeInfo(source: String): SpanTypeInfo;

}
