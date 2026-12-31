package anyparse.query;

/** The types a file's declarations are written with, by binding-span start: `TypeInfoProvider.declaredTypes` and `declaredTypeSources`. */
typedef BindingTypes = {

	/** The simple name of each nominal type. */
	final nominals: Map<Int, String>;

	/** Each type as the file writes it, its qualifier and arguments kept. */
	final sources: Map<Int, String>;

}

/**
 * Optional capability a `GrammarPlugin` may ALSO implement to expose declared-
 * type information the simplified `QueryNode` projection drops. A grammar that
 * does not implement it leaves every type unresolved, so consumers `Std.downcast`
 * to it and fall back to their conservative default when it is absent — never
 * required of a plugin.
 */
@:nullSafety(Strict) interface TypeInfoProvider {

	/**
	 * Maps each declaration's binding-span start offset (the same `from` a
	 * scope-resolved reference binds to — see `Refs.RefHit.bindingSpan`) to the
	 * SIMPLE name of its declared type, for every local / parameter / field that
	 * carries an explicit nominal `:Type` annotation. A PARAMETRIC one IS present,
	 * under its outer nominal — `var xs: Array<Int>` → `Array`, and so is a
	 * `Null<…>` wrapper, under `Null` (a consumer that means the wrapped type has
	 * to unwrap it itself; `nullableWrapperTypeNames` names the wrappers). A
	 * declaration with no annotation, or a NON-NOMINAL type (a function type, an
	 * anonymous structure), is absent — its receiver stays unresolved. That
	 * absence is the map's other job: `CrossRenameMember` reads a key's PRESENCE
	 * as the AST's verdict that an annotation is nominal at all, then takes the
	 * written path from `declaredTypeSources`, because a text read of the source
	 * cannot tell `pkg.Other<Int>` from `pkg.Other<Int> -> Void`.
	 */
	public function declaredTypes(source: String): Map<Int, String>;

	/**
	 * Maps each FUNCTION declaration's binding-span `from` (the same `from` a
	 * scope-resolved call callee binds to) to the SIMPLE outer-nominal name of its
	 * declared return type — `function f():Null<Foo>` → `Null`, `:Array<Int>` →
	 * `Array`. The return-type counterpart of `declaredTypes` (which covers
	 * value-carrying `:Type` fields, whose grammar field is `type`, NOT a
	 * function's `returnType`). A function with no explicit return annotation, or a
	 * non-nominal return, is absent. Lets a consumer resolve a call result's
	 * nullability without the `QueryNode` projection carrying return types.
	 */
	public function returnTypes(source: String): Map<Int, String>;

	/**
	 * Maps a property-bearing member's binding-span `from` to whether its read
	 * accessor is a getter (`get` / `dynamic` → true) vs a plain stored read. A
	 * plain field (no accessor clause) is ABSENT. Lets a consumer decide whether
	 * `value.field` is a side-effect-free read once the member is located.
	 */
	public function propertyAccessors(source: String): Map<Int, Bool>;

	/**
	 * Maps a property-bearing member's binding-span `from` to whether its WRITE
	 * accessor is a setter (`set` / `dynamic` -> true) vs a plain stored write
	 * (`default` / `null` / `never`). A plain field (no accessor clause) is ABSENT.
	 * The write-side counterpart of `propertyAccessors`: lets a consumer decide
	 * whether a located member has a real set-accessor.
	 */
	public function propertyWriteAccessors(source: String): Map<Int, Bool>;

	/**
	 * Maps a property-bearing member's binding-span `from` — the keys of `propertyAccessors` — to the two identifiers of
	 * its `(read, write)` accessor clause, as the grammar parsed them. A plain field, and a clause that does not name both
	 * slots, is ABSENT. The ids the two accessor maps reduce to booleans, for a consumer that asks what the clause says.
	 */
	public function accessorClauses(source: String): Map<Int, AccessorClause>;

	/**
	 * Maps each declaration's binding-span `from` to the VERBATIM source text of its
	 * `:Type` annotation — `var x: Array<Int>` → the substring `Array<Int>`. Lets a
	 * consumer compare two annotations by their written form (sound within one file:
	 * a byte-identical type source denotes the same type) instead of a
	 * package-stripped simple name, and recovers the dotted PATH that
	 * `declaredTypes` drops.
	 *
	 * Keyed by the same walk as `declaredTypes` but under a WEAKER condition — the
	 * annotation node needs a span, not a nominal name — so its key set is a
	 * SUPERSET, and the extra keys are exactly the non-nominal annotations. Read
	 * the two together when both the nominality verdict and the path are needed;
	 * neither alone answers both.
	 */
	public function declaredTypeSources(source: String): Map<Int, String>;

	/**
	 * Maps each typed-cast / type-check node's payload `span.from` to the VERBATIM
	 * source text of its TARGET type — `cast(expr, Array<Int>)` / `(expr : Array<Int>)`
	 * → `Array<Int>`. The written-form counterpart of `declaredTypes` for casts,
	 * recovered from the grammar AST that the `QueryNode` projection drops. A grammar
	 * without typed casts returns an empty map.
	 */
	public function castTargetSources(source: String): Map<Int, String>;

	/**
	 * Maps each declaration that declares type PARAMETERS — a type, a function, an enum constructor —
	 * by its span `from` (the span of its `QueryNode`) to their names in declaration order:
	 * `class Cell<Data, K:B>` → `['Data', 'K']`. The projection keeps only a parameter's constraint,
	 * so this is the one carrier of the names; a declaration with none has no key.
	 */
	public function typeParamNames(source: String): Map<Int, Array<String>>;

	/**
	 * Maps each simple type name brought into scope by a plain `import a.b.X;` to
	 * its fully-qualified path (`X` → `a.b.X`). Aliased imports (`import a.b.X as Y;` —
	 * the original path is not exposed by the grammar), wildcard imports, and `using`
	 * are excluded. Lets a consumer canonicalize a bare type reference to an FQN and
	 * thus tell `Eof` (imported `haxe.io.Eof`) from a qualified `sys.io.Eof`.
	 *
	 * `path` is where `source` is stored, and passing it adds the bindings the module
	 * receives from an AMBIENT import source it does not spell (`ambientImportSources`) —
	 * outranked by the module's own imports, a nearer source outranking a farther one. A
	 * caller that omits it gets the module's own imports only, which is every binding a
	 * grammar with no ambient-import concept has.
	 */
	public function importMap(source: String, ?path: String): Map<String, String>;

}
