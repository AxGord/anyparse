package anyparse.query;

/**
 * What `CachingGrammarPlugin` needs a full parsed root for, and memoises: one constructor per such projection of `ParsedRootProvider`.
 *
 * `declarationsOf` has none: it reads a held root but does not need one, and a root kept until it asks would be held to the end of
 * most runs.
 */
@:nullSafety(Strict) enum RootProjection {

	/** `parseFile`. */
	Tree;

	/** `parseFileTypeRefs`. */
	TypeRefTree;

	/** `spanTypeInfo`. */
	SpanInfo;

	/** `importMap`, under any path spelling. */
	ImportMap;

}
