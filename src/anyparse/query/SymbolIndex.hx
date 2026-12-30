package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.runtime.Span;

using anyparse.util.Groups;
using Lambda;

/**
 * The four import-statement forms a Haxe file may carry, distinguished
 * structurally so a consumer can decide which forms participate in a
 * symbol move / rewrite. Modelled as a zero-cost `enum abstract(Int)`
 * because the kind carries no associated data.
 *
 *  - `Import` — `import pkg.Module;` / `import pkg.Module.SubType;`.
 *  - `Alias`  — `import pkg.Module as U;` (the grammar puts only the ALIAS in
 *    the node's name slot, so `raw` holds the alias; the aliased path is
 *    decoded out of the statement source into `ImportInfo.aliasTarget`).
 *  - `Wild`   — `import pkg.*;` (the `raw` slot holds `pkg.*`).
 *  - `Using`  — `using pkg.Module;`.
 */
enum abstract ImportKind(Int) {
	final Import = 0;
	final Alias = 1;
	final Wild = 2;
	final Using = 3;
}

/**
 * One import / using statement extracted from a file's declarations. `raw`
 * is the verbatim payload the grammar exposes for the kind (the dotted path
 * for `Import` / `Using`, the alias for `Alias`, `pkg.*` for `Wild`); `alias`
 * is the bound alias when the kind is `Alias`, else null; `span` is the
 * statement's source range.
 *
 * `aliasTarget` is the DOTTED PATH an `Alias` statement binds that alias to —
 * the half `raw` cannot carry, read off the node's `target` slot, which the
 * grammar declares (`@:queryTarget`). Null for every other kind and for an alias
 * node with no target. Without it the index
 * cannot tell that `class C extends U` under `import pkg.Base as U;` is a
 * subtype of `Base`, and `hasSubtype` answering false is a licence SIX autofix
 * consumers take to delete or rewrite: `prefer-inline` and `prefer-enum-abstract` read
 * it directly, and `unused-private` (both arms), `naming` and `unused-parameter` read it
 * through `RefactorSupport.isPrivateMemberConfined`. Count the seam, not the list — a
 * new reader of either one inherits the answer.
 *
 * `guarded` is true when the statement was LIFTED out of a `#if ... #end`
 * region rather than written at the file top level. It participates in type
 * resolution like any other import (it genuinely brings a name into scope
 * under its guard), but a consumer that MUTATES on the basis of an import —
 * placing a fresh import after the last one (`MoveSymbol`), or deleting an
 * unreferenced one (`unused-import`) — must treat it specially: its position
 * is inside a conditional region, and its "unused" verdict is unverifiable
 * because usage is `#if`-conditional while the reference scan is branch-blind.
 */
typedef ImportInfo = {

	final raw: String;
	final kind: ImportKind;
	final alias: Null<String>;
	final aliasTarget: Null<String>;

	/** The keyword an alias import writes before its alias (`GrammarPlugin.importAliasKeywords`); null for every other kind. */
	final aliasKeyword: Null<String>;

	final span: Span;
	final guarded: Bool;

}

/**
 * One ambient source's imports as they reach a file that does not spell them: the source `file`
 * they were read from, and the statements it carries.
 *
 * Grouped rather than flattened because the group is what carries PRECEDENCE — a nearer source
 * outranks a farther one for a simple name both bind — and because a consumer that reports or
 * rewrites such a statement needs the file its `span` belongs to.
 */
typedef AmbientImportGroup = { var file: String; var imports: Array<ImportInfo>; }

/**
 * One top-level type declaration. `kind` is the grammar's decl-node
 * kind string (`ClassDecl` / `InterfaceDecl` / `EnumDecl` /
 * `TypedefDecl` / `AbstractDecl`); `isMain` is true when the type's
 * name equals the file basename — i.e. it is the module's main type,
 * importable as `import <package>.<Basename>;`.
 */
typedef MemberInfo = {

	/** The member's name. */
	final name: String;

	/**
	 * True when the member is a property whose READ accessor is a getter (`get`
	 * / `dynamic`) — reading it runs code. A plain field / method is false.
	 */
	final hasGetter: Bool;

	/**
	 * True when the member is a property whose WRITE accessor is a setter (`set` / `dynamic`) - writing
	 * it runs code. A plain field / final / `(default|null|never)` write slot is false (no set-accessor).
	 */
	final hasSetter: Bool;

	/**
	 * The member's return type OUTER nominal (last `.` segment, `Null<T>` → `Null`), or null for a field
	 * / `Void` / unannotated return. Drives cross-file `Null<T>`-return nullable-source resolution.
	 */
	final returnNominal: Null<String>;

	/**
	 * The member's VERBATIM declared RETURN type source (`Null<T>` and a dotted path preserved), or null
	 * for a field / an unannotated return. The written form `returnNominal` reduces to a last segment,
	 * which is what a reader binding the name in the declaring file's scope needs instead. Read off the span
	 * info (`SpanTypeInfo.returnTypeSources`), so a type parameter's bound, which the query tree flattens
	 * beside the return (`function f<T:Int>(x:T) {}`), is never taken for one.
	 */
	final returnSource: Null<String>;

	/**
	 * True when the member carries the grammar's signature-overload annotation
	 * (`RefShape.signatureOverloadMetaName`, Haxe `@:overload`): a call may select another signature,
	 * so `returnSource` is not the only return type a call to it can have.
	 */
	final hasOverloadMeta: Bool;

	/**
	 * The signatures a call to the member may select, in the order the compiler tries them (`callUnification.ml`,
	 * `unify_field_call`: the field's own type, then `cf_overloads`, which `init_meta_overloads` fills in written order):
	 * the member's own, then the one each signature-overload annotation on it writes. Empty for a member that is no function.
	 * What `OverloadSelection` picks from, the return type of each read off the span info (`SpanTypeInfo.returnTypeSources`).
	 */
	final signatures: Array<CallSignature>;

	/**
	 * The member's VERBATIM declared type SOURCE — the written `:Type` text (`Null<T>`
	 * preserved), or null for an unannotated / inference-typed / function member (whose annotation
	 * is a `returnType`, not a `type`). Drives cross-file `Type.staticField` read-type resolution.
	 */
	final typeSource: Null<String>;

	/**
	 * The VERBATIM declared type SOURCE of the member's FIRST parameter (`static function
	 * trim(s:String)` → `String`), or null when the member declares no parameter, its first
	 * parameter carries no annotation, or it is not a function at all.
	 *
	 * The one fact a `using` STATIC EXTENSION needs that no other field here carries. `using M`
	 * makes `M.m(first, …)` reachable as `<recv>.m(…)` ONLY for a receiver the first parameter
	 * accepts, so nothing may take `returnNominal` as such a call's type without matching the
	 * receiver against THIS source first — `StructuralTypes.receiverFitsParameter` is that join.
	 */
	final firstParamTypeSource: Null<String>;

	/**
	 * The written types of ALL the member's parameters, in order — `null` for one written without a type;
	 * empty for a member that is not a function. What a caller needs to tell, from the declaration alone,
	 * whether a call can run user code through an argument (a function-typed parameter, or one of a type
	 * whose implicitly-called methods a call may run).
	 */
	final paramTypeSources: Array<Null<String>>;

	/**
	 * The position of the first parameter a call may leave out — `?p`, or one carrying a default value — the count for none
	 * (`CallGraphNames.DeclaredParams.skippableFrom`): where a call's arguments stop binding by position alone.
	 */
	final paramSkippableFrom: Int;

	/** True when the member's last parameter is a rest parameter, which takes every argument from its position on. */
	final paramRest: Bool;

	/**
	 * The member's EXPLICIT visibility keyword as WRITTEN (`public` / `private`), or null
	 * when its modifier run carries none. Drives cross-file override-visibility resolution.
	 */
	final visibility: Null<String>;

	/**
	 * True when the member's modifier run carries the grammar's override modifier — an unmarked
	 * override's effective visibility comes from the supertype, not the container default.
	 */
	final isOverride: Bool;

	/**
	 * The grammar member-decl kind the member projected as (`VarMember` / `FinalMember` / `FnMember` / `SimpleCtor`
	 * / …) — lets a consumer tell a FIELD from a method or an enum constructor without re-walking the tree.
	 */
	final kind: String;

	/**
	 * Byte offset where the member's DECLARATION node starts, in its own file's source. The
	 * position a rename takes as its cursor, so a consumer holding only the index can address a
	 * member declaration in a file it has not walked — `overrideFamilyOf` hands it out so an
	 * override in another file can be renamed with its base.
	 */
	final declFrom: Int;

	/**
	 * True when the member's modifier run carries the grammar's `static` modifier. A
	 * type-qualified `Type.member` reference normally resolves only to a static member —
	 * with one exception a consumer must handle itself: an enum-abstract VALUE is written
	 * without `static`, yet `Ea.VALUE` is exactly how it is referenced.
	 */
	final isStatic: Bool;

	/**
	 * True when the member's modifier run carries the grammar's `inline` modifier
	 * — an inlined field's value is a compile-time constant at every use site.
	 */
	final isInline: Bool;

	/**
	 * True when the member's modifier run carries the grammar's MACRO modifier
	 * (`RefShape.macroModifierKind`) — the member runs at COMPILE time and receives its
	 * arguments as unevaluated syntax. A consumer rewriting an argument expression must
	 * bail on such a call: a macro that pattern-matches the argument's SHAPE (a string
	 * constant, an identifier) sees the rewrite, and no structural check can tell whether
	 * it tolerates one. False for a grammar declaring no macro modifier.
	 */
	final isMacro: Bool;

	/**
	 * The node KIND the argument of every operator-overload annotation
	 * (`RefShape.operatorOverloadMetaName`) on this member projects as — `@:op(A + B)` records
	 * the grammar addition kind, `@:op(!A)` its logical-not kind. Empty for a member carrying
	 * none, which is every member of every non-abstract type: only an abstract may overload an
	 * operator.
	 *
	 * The KIND rather than the annotation text, because that is the form a consumer can compare
	 * WITHOUT spelling an operator symbol: a check holding an operator node already has its kind,
	 * and the two forms that share one symbol — the binary `A - B` and the prefix `-A` — project
	 * as different kinds, so the grammar tells them apart instead of a text rule here.
	 *
	 * This is what makes `OperatorSelection` answerable at all: whether the `+` a check is about
	 * to rewrite is string concatenation or an operator a type declares for itself is a question
	 * about a DECLARATION that usually lives in another file.
	 */
	final operatorOverloads: Array<String>;

	/**
	 * The node KIND of a FIELD member's initializer (`final A = 1;` → the grammar's integer-literal
	 * kind), or null for a field written without one (`var A;`, `var a: Int;`) and for every member
	 * that is not a field (`RefShape.fieldDeclKinds`). A `#if` value spliced into the initializer
	 * projects as its own region kind, never as a literal, so a reader whitelisting literal kinds
	 * refuses it by construction.
	 *
	 * With `initializerSource`, the one fact a check needs to KNOW a constant's value — what an
	 * enum-abstract value or a `static inline` field equals — without re-parsing the declaring file:
	 * `prefer-switch` reads it to prove that no two `case` patterns it would emit denote one value.
	 */
	final initializerKind: Null<String>;

	/** The VERBATIM source of the initializer `initializerKind` describes; null exactly when that is. */
	final initializerSource: Null<String>;

	/**
	 * True when the member carries the grammar's implicit-conversion annotation
	 * (`ExecutionShape.implicitConversionMetaName`) — a `@:from` on an abstract, whose body the
	 * compiler RUNS wherever a value of the source type is written where this type is
	 * expected. The fact `resolvesToConversionFreeType` turns on: a rewrite that narrows a
	 * binding's declared type from a top type to such an abstract compiles and silently
	 * gains that call. A header `from X` clause generates no code and is not recorded here.
	 */
	final isImplicitConversion: Bool;

	/**
	 * True when the member carries an annotation under which the language calls it IMPLICITLY
	 * (`ExecutionShape.implicitCallMetaNames`: an operator, an index access, a conversion, a field-name
	 * fallback) — code no call site names.
	 */
	final isImplicitCall: Bool;

	/**
	 * The implicit-call annotations (`ExecutionShape.implicitCallMetaNames`) the member carries, by name — which of the
	 * language's implicit channels runs it: an operator, an index access, a conversion, a field-name fallback.
	 */
	final implicitCallMetas: Array<String>;

	/**
	 * True when the member's modifier run carries the grammar's `dynamic` modifier (`RefShape.dynamicModifierKind`):
	 * the program may REASSIGN the method, so a call to it runs whatever function value it holds.
	 */
	final isDynamic: Bool;

	/** True when the member's modifier run carries the grammar's extern modifier (`RefShape.externModifierKind`). */
	final isExtern: Bool;

	/**
	 * True when the member's modifier run carries the grammar's overload modifier (`RefShape.overloadModifierKind`):
	 * it is one of several same-named signatures, so its name alone does not pick a function.
	 */
	final isOverload: Bool;

	/**
	 * The type parameters a METHOD declares on its own header (`function f<T, U:B>()` → `['T', 'U']`),
	 * in order; empty for any other member and for a method that declares none.
	 */
	final typeParamNames: Array<String>;

	/** The names of the annotations on the member, in source order (`@:generic`, `@:keep`, …). */
	final metaNames: Array<String>;

	/**
	 * True when the member carries an annotation that keeps it out of the extension channel
	 * (`ExecutionShape.extensionExcludingMetaNames`, Haxe `@:noUsing`): `using` never binds it.
	 */
	final excludedFromExtensions: Bool;

	/**
	 * True when the member is an OPTIONAL field of a structure: written `?name: T`, `var ?name: T` / `final ?name: T` (a node
	 * of `RefShape.optionalParamKind` carrying the name) or under the structure's optional annotation
	 * (`RefShape.optionalFieldMetaName`, `@:optional`). A read of it carries the language's optional-value type
	 * (`MemberLookup.memberRead`, 4.3.7: `Null<T>`). False for a member of any host but a structure.
	 */
	final optional: Bool;

	/**
	 * True when the member's DECLARATION sits under a `conditionalMemberKind` host — the
	 * member is written inside a `#if` region rather than at plain type-body level.
	 * Mirrors `ImportInfo.guarded`: the declaration genuinely exists, but its presence is
	 * branch-dependent while the index is branch-blind, so a consumer that reasons about
	 * the member (a constant-folding rewrite) must bail on it. It does NOT cover a
	 * branch-dependent VALUE on an unconditional declaration
	 * (`static inline final A:Int = #if js 1 #else 2 #end;`): that member is a direct
	 * child of the type body, so `guarded` is false.
	 */
	final guarded: Bool;

};

/**
 * A cross-file index entry for one top-level type: its `name` / `kind` / `span`, whether it is the module `isMain`
 * type, its direct `supertypes` and `members`, and `isAnonStruct`. Feeds cross-file-safe rename and move-symbol gates.
 */
typedef TypeDeclInfo = {

	final name: String;
	final kind: String;
	final span: Span;
	final isMain: Bool;

	/**
	 * Whether the declaration carries a NON-PUBLIC visibility modifier — Haxe's module-`private`
	 * type, visible by simple name only inside its own module. A binding walk that answers what a
	 * name means in ANOTHER file must skip one: counting it invents a binding the compiler refuses
	 * (`Type not found`), and a mutation gate reading that phantom refuses a move that was correct.
	 * Inside the declaring module the flag is irrelevant — the module's own types are all visible.
	 *
	 * False for a declaration whose `private` sits inside a `#if` region: the modifier is a
	 * NAMELESS sibling node and only the type declaration itself is lifted out of the region, so
	 * the run never reaches this record. That direction keeps the phantom rather than inventing an
	 * invisibility, which is the conservative half.
	 */
	final isPrivate: Bool;

	/**
	 * Whether the declaration carries the language's EXTERN modifier — a type whose runtime
	 * representation belongs to the target rather than to the compiler. Load-bearing for any
	 * consumer reasoning about what a runtime does with an instance: an extern type's methods
	 * are declarations over a foreign object, so a non-extern type's method is the one the
	 * compiler provably wires every use to. `redundant-tostring` reads it to tell a Haxe
	 * `toString` the runtime's string coercion also calls from an `extern class Date` /
	 * `extern class Array` whose coercion goes native and diverges.
	 */
	final isExtern: Bool;

	/**
	 * Whether the declaration is a FINAL class — no type can extend it, so a method it declares has no
	 * override anywhere. Read from the grammar's final-class declaration kind (`RefShape.finalClassDeclKind`);
	 * false for every other kind of declaration.
	 */
	final isFinal: Bool;

	/**
	 * The number of type parameters written on the declaration header
	 * (`class Box<T, U>` → 2; 0 = non-generic). Drives bare-`new` local-type
	 * annotation: an arity-0 type's written name IS its complete type.
	 */
	final typeParamArity: Int;

	/**
	 * The WRITTEN names of the declaration header's type parameters, in header order
	 * (`class Box<T:Item, K>` → `['T', 'K']`). Lets a consumer substitute a member declared as
	 * one of them for the matching type ARGUMENT of the receiver that reached it.
	 *
	 * EMPTY when the header carries none — the grammar's own reading
	 * (`TypeInfoProvider.typeParamNames`), so every written parameter has its name and the list's
	 * length is `typeParamArity`. The list is POSITIONAL: its index IS the argument index a consumer
	 * substitutes through.
	 */
	final typeParamNames: Array<String>;

	/**
	 * The default type each type parameter of the header writes (`class Box<T = Int>` -> `['Int']`), positional to
	 * `typeParamNames` and null for a parameter without one: verbatim, in the declaring file's terms. A reference that
	 * leaves trailing arguments out names the type applied to these (4.3.7: `Box` is `Box<Int>`, inside `Box` too).
	 */
	final typeParamDefaults: Array<Null<String>>;

	/**
	 * Simple names (last `.` segment) of this type's `extends` / `implements`
	 * targets — its direct supertypes. Drives `hasSubtype`, the first gate of a
	 * cross-file-safe private-member rename (a subtype could access the member).
	 */
	final supertypes: Array<String>;

	/**
	 * The VERBATIM written names of this type's `extends` / `implements` targets
	 * (qualified when written qualified), parallel to `supertypes`. Preserves the
	 * dotted path a simple-name reduction loses, so a supertype reference can be
	 * resolved to a SINGLE declaring type — import / qualified-path aware — rather
	 * than unioned across every same-simple-name decl. Drives
	 * `inheritsMemberUnambiguously`.
	 */
	final supertypesRaw: Array<String>;

	/**
	 * The `extends` / `implements` targets as the source writes them, type arguments included
	 * (`Box<W>`) — what binds a supertype's type parameters for a member it declares with one.
	 */
	final supertypesWritten: Array<String>;

	/**
	 * Simple names (last `.` segment) of the type's `implements` targets ONLY — the
	 * interfaces it declares itself to satisfy, a subset of `supertypes` excluding the
	 * `extends` superclass / super-interfaces. Drives the interface-mutability gate: a
	 * field whose name an implemented interface declares as a member is pinned to that
	 * interface's property access and cannot become `final`.
	 */
	final interfaces: Array<String>;

	/**
	 * True when this is a `typedef X = {…}` anonymous struct — its fields
	 * can never be properties, so field access on it is side-effect-free.
	 */
	final isAnonStruct: Bool;

	/**
	 * The SIMPLE outer nominal a plain `typedef T = <Target>;` re-points at (`Widget`,
	 * `pkg.Deep.Thing` -> `Thing`, `Array<Int>` -> `Array`), or null for every other decl AND
	 * for an alias the builder could not read as a nominal path (a function type, a constraint
	 * form). Read from source because the projection carries no alias link: a `TypedefDecl`
	 * naming another type has NO children. Null must be read as "not resolvable", never as
	 * "aliases nothing" — an alias whose target is unknown hosts unknown members.
	 */
	final aliasTargetNominal: Null<String>;

	/**
	 * The VERBATIM head path of the same alias target — qualified when written qualified, type
	 * arguments stripped (`typedef List<T> = haxe.ds.List<T>` -> `haxe.ds.List`) — parallel to
	 * `aliasTargetNominal` exactly as `supertypesRaw` is to `supertypes`, and null under exactly
	 * the same conditions.
	 *
	 * The package a simple-name reduction throws away is what makes an alias hop RESOLVABLE. The
	 * std's two most common containers are top-level aliases re-pointing at a packaged type of
	 * the SAME simple name and importing nothing (`/std/List.hx`, `/std/Map.hx`), so a hop on the
	 * simple name resolves back to the ALIAS ITSELF and every closure walk through them stops
	 * dead. Read this wherever an alias link is FOLLOWED; read `aliasTargetNominal` only where the
	 * answer is compared against another simple name.
	 */
	final aliasTargetRaw: Null<String>;

	/**
	 * The type a plain `typedef` aliases as written, its type arguments included (`typedef P = E<String, Int>` ->
	 * `E<String, Int>`); null exactly when `aliasTargetRaw` is. What the alias stands for when the arguments decide it (a
	 * generic abstract's casts, `AbstractCasts.appliedAlias`).
	 */
	final aliasTargetWritten: Null<String>;

	/**
	 * True when the type declaration carries `@:rtti` metadata directly. Such a
	 * class is serialized by reflecting on its runtime field NAMES (e.g. model
	 * Node), so a naming autofix must not rename its fields. Feeds
	 * `transitivelyCarriesRtti` for the subtype-ward serialization guard.
	 */
	final hasRtti: Bool;

	/**
	 * True when the declaration carries a `@:build` macro directly — the macro may add members
	 * this index never sees, so a check reasoning about the type's member set must bail.
	 */
	final hasBuild: Bool;

	/**
	 * True when the declaration carries `@:autoBuild`. Unlike `hasBuild` this says nothing about
	 * THIS type's members: the macro runs on every DESCENDANT (subclass / implementor), so the
	 * flag must be read while walking a chain UPWARD — a type whose ancestor carries it has an
	 * invisible generated member set of its own.
	 */
	final hasAutoBuild: Bool;

	/**
	 * The callee path of every build-macro call the declaration's metadata writes (`RefShape.typeBuildMacroMetaNames`, Haxe
	 * `@:autoBuild(pkg.Mod.fn())` -> `pkg.Mod.fn`), read off the metadata's argument nodes in source order; an argument that is
	 * not a call of a dotted path adds nothing. What names the builder MODULE a reader of the macro's own source looks up.
	 */
	final buildMacroPaths: Array<String>;

	/**
	 * True when the declaration carries a tag the grammar names in `RefShape.macroMadeTypeMetaNames` (Haxe
	 * `@:genericBuild`): every instantiation is a type the macro makes, so the written kind says nothing about what a binding
	 * of it is. Read by `TypeTraits.abstractRebindsThis`, which must answer "may rebind" for it.
	 */
	final isMacroMade: Bool;

	/**
	 * True when the declaration carries `@:keep` — its members are reached by machinery no source
	 * scan models (reflection, a framework's runtime lookup), so none of them is provably dead.
	 */
	final hasKeep: Bool;

	/**
	 * True when the declaration is an enum abstract however it is spelled: the grammar's own kind, or a plain abstract kind
	 * carrying the legacy annotation (`RefShape.enumAbstractMetaName`). Only such a type's values are bare names.
	 */
	final isEnumAbstract: Bool;

	/**
	 * True when the declaration carries a metadata under which the language constructs an instance from a
	 * literal (`ExecutionShape.implicitConstructionTypeMetaNames`, Haxe `@:structInit`) — a constructor run no `new`
	 * names, which a call graph must find without loading the declaring file.
	 */
	final constructsFromLiteral: Bool;

	/**
	 * True when the declaration carries a metadata that brings static extensions in wherever a value of the type is
	 * (`ExecutionShape.extensionTypeMetaNames`, Haxe `@:using`) — whether or not it sits in a conditional region, which
	 * the index lifts — so a call no member of the type declares may run an extension no import names.
	 */
	final bringsExtensions: Bool;

	/**
	 * The paths the declaration's extension metadata writes (`ExecutionShape.extensionTypeMetaNames`, Haxe `@:using(a.B,
	 * c.D)`), every argument of every such annotation in source order — each a module or `Module.Sub` path the compiler
	 * reads ABSOLUTELY, never against the declaring package. Null when an argument is not a dotted path, and for a
	 * declaration two `#if` branches of which write different lists.
	 */
	final extensionTypesRaw: Null<Array<String>>;

	/** This type's directly-declared members (name + getter-property flag), for type-aware purity. */
	final members: Array<MemberInfo>;

	/**
	 * True for an `abstract` declaration that may REBIND its underlying `this` — it either writes
	 * `this` in a member OTHER than the constructor (a non-`new` `this =` compiles only in an
	 * `inline` member, and calling such a writer on a `final` binding is a transitive compile error),
	 * or carries a `@:build` / `@:autoBuild` macro that could generate an invisible such member
	 * (conservative). Always false for a non-abstract kind — its methods mutate the instance, never
	 * the binding.
	 */
	final abstractSelfRebind: Bool;

	/**
	 * The SIMPLE name of a `@:forward` abstract's underlying type (its first `Named` child), or null
	 * when the decl is not a `@:forward` abstract. `@:forward` routes method calls to the underlying,
	 * so whether such a call can rebind the binding is decided by the underlying: a class underlying
	 * mutates the object (final-safe), an abstract underlying recurses. Null for every non-forward or
	 * non-abstract decl.
	 */
	final abstractForwardUnderlying: Null<String>;

	/**
	 * The WRITTEN head path of an abstract's underlying type — the `(…)` after its header, type
	 * arguments stripped (`abstract A<T>(Null<T>)` -> `Null`, `enum abstract E(Int)` -> `Int`) — or
	 * null for every other decl AND for an abstract whose underlying is not a plain nominal path (a
	 * `@:coreType` one with none, a function or anonymous type), and for a `#if`-guarded one, for
	 * `aliasTargetRaw`'s reason. Read from source: the projection cannot tell the underlying's
	 * `Named` child from a type-parameter constraint's. Null reads as "not resolvable".
	 */
	final underlyingRaw: Null<String>;

	/**
	 * Every `#if` branch declaring the type, in source order — one for a declaration written once (`DeclBranch`): its kind,
	 * its range and, for an abstract, the casts its header writes. What one build of the type declares is one branch; which
	 * branches a run's builds compile is `BuildBranches`'.
	 */
	final branches: Array<DeclBranch>;

	/**
	 * True when the declaration sits inside a `#if` region. The index keeps ONE declaration per name
	 * and the other branches may declare that name differently, so a proof about what the name
	 * denotes must refuse a guarded one.
	 */
	final guarded: Bool;

	/**
	 * The members a `@:forward(a, b)` abstract forwards to its underlying type, or null when its `@:forward`
	 * names none (it forwards every member) or it is not a forwarding abstract.
	 */
	final forwardedMembers: Null<Array<String>>;

};

/**
 * The header of one `#if` branch of an abstract declaration, as its implicit casts read it (`DeclBranch.clauses`): the
 * types its `from` and `to` clauses write, in source order and verbatim, and whether a cast through one of them allows a
 * further abstract cast (`RefShape.transitiveCastTypeMetaNames`) or picks its cast by type arguments
 * (`RefShape.typeSelectedAbstractMetaName`).
 */
typedef CastClauses = {
	final from: Array<String>;
	final to: Array<String>;
	final transitive: Bool;
	final typeSelected: Bool;
}

/**
 * One `#if` branch declaring a type (`TypeDeclInfo.branches`): what one build of it is.
 */
typedef DeclBranch = {

	/** The declaration kind the branch writes (an abstract in one build, a `typedef` in another). */
	final kind: String;

	/**
	 * The range of the branch's whole declaration, its members included: a member of the type (`TypeDeclInfo.members`, the
	 * union of every branch's) belongs to this branch when its `declFrom` lies inside it.
	 */
	final span: Span;

	/**
	 * The casts the header of an abstract branch writes; null for a branch of any other kind, and for an abstract whose
	 * header puts a clause under `#if` or is shared by `#if` branches (a split-header region names one branch's head only).
	 */
	final clauses: Null<CastClauses>;

	/**
	 * The written path of the type a `typedef` branch aliases (`TypeDeclInfo.aliasTargetRaw`, which a declaration under `#if`
	 * leaves null); null for a branch of any other kind and for a target that is no plain path.
	 */
	final aliasTargetRaw: Null<String>;

}

/**
 * A cross-file index entry for one source file: its `file` path, `pkg` / `module`, `imports`, declared `types`, and
 * `accessGrants` (types it `@:access(...)`-grants itself private reach into). The unit `SymbolIndex` aggregates.
 *
 * Everything but the two ambient fields is shared by the run's indexes (`DeclarationRecords`), so nothing writes it after
 * the extraction; the ambient ones are this record's own.
 */
typedef FileInfo = {

	final file: String;
	final pkg: String;
	final module: String;
	final imports: Array<ImportInfo>;
	final types: Array<TypeDeclInfo>;

	/**
	 * The imports this file receives from an AMBIENT source it does not spell — a per-directory
	 * `import.hx`, a global-using file — NEAREST group first, so an earlier group's binding of a
	 * simple name outranks a later one's and the file's own `imports` outrank the whole chain.
	 *
	 * Deliberately NOT merged into `imports`: a rule judging the file's own import list must not
	 * see a statement the file does not carry, and every `span` here addresses the GROUP's file,
	 * never this one, so an edit driven off one would land in the wrong file.
	 */
	var ambientImports: Array<AmbientImportGroup>;

	/**
	 * False when the ambient chain could not be bounded at its source root, so names the chain
	 * binds may be missing. An ambient binding OUTRANKS a same-package type, so a consumer that
	 * PINS a written reference to one declaration must refuse on a false rather than resolve
	 * against a chain it knows is short.
	 */
	var ambientImportsBounded: Bool;

	/**
	 * Every argument of an `@:access(...)` metadata in this file, as the dotted path it is written — a
	 * type, an enclosing package or a single member this file grants itself private access to.
	 * `RawSourceScan.grantsAccessTo` is the one reading of them.
	 */
	final accessGrants: Array<String>;

	/**
	 * Per type holding a reification (`RefShape.opaqueKinds`, Haxe `macro …`), every name the reification spells: code its
	 * macros emit into a caller — directly, through a helper, a chain or a build macro — where it is access-checked as the
	 * caller's own. A name computed into the tree (`$i{…}`) is not spelled, so not here.
	 */
	final reifications: Array<Reification>;

	/**
	 * The module's module-level value declarations (`RefShape.moduleValueDeclKinds`: a function, a `var`, a `final`), each
	 * one in source order, a conditional region's included — what a bare name in the module means, in the builds that compile
	 * it, before any static an import brings in under it (`ValueNameBinding.moduleValuesAt`) — and
	 * the one reading of the module-level fields an import of the module brings (`ImportBindings`).
	 */
	final moduleFields: Array<ModuleField>;

}

/** The names one type's reifications spell (`FileInfo.reifications`). */
typedef Reification = { final typeName: String; final names: Array<String>; }

/** One module-level value declaration of a file (`FileInfo.moduleFields`): its name, and the span of the node declaring it. */
typedef ModuleField = {

	final name: String;

	/** The declaring node's span — where a reference's binding to it starts, and where its `#if` branch is read. */
	final span: Span;

	/** Whether it is declared `private`: its module reads it, no import brings it. */
	final isPrivate: Bool;

}

/**
 * One PROVEN member of an override family — a type that redeclares the base's member and is
 * provably a subtype of it, paired with its declaring file and the offset of its own declaration.
 * A rename of the base must rewrite each of these in the same atomic edit set: leaving one behind
 * emits `override function f` overriding nothing, which does not compile.
 */
typedef OverrideFamilyMember = {

	var file: String;
	var typeName: String;

	/** Offset of the override's own declaration node, usable as a rename cursor. */
	var declFrom: Int;

}

/**
 * A type declaration paired with its declaring file, for the inheritance-resolution walk.
 *
 * Public because the index's own query layers — `SubtypeGraph`, `MemberLookup`, `StructuralTypes`,
 * `MemberPathWalk`, `TypeTraits` — are separate modules, and a module-private typedef is invisible
 * to them.
 */
typedef ResolvedType = { var file: FileInfo; var type: TypeDeclInfo; };

/**
 * The project-wide symbol index: a collection of per-file `FileInfo` records answering cross-file
 * questions a single-file parse cannot. It holds the indexed DATA — the files, their sources, the
 * paths the parser skipped — and hands that data to one query layer per QUESTION, each reachable
 * as a field on the index:
 *
 *  - `refs` (`TypeRefIndex`) — which files declare a name, and which declaration a written type
 *    reference denotes in a given file's scope. Every layer below resolves through it.
 *  - `subtypes` (`SubtypeGraph`) — the inheritance closure in both directions.
 *  - `typing` (`TypingService`) — the typing questions asked of these declarations: `typing.members`
 *    (`MemberLookup`, what a named type declares or inherits) and `typing.structural` (`StructuralTypes`,
 *    unification with an anonymous or builtin structure), with the answers it remembers by declaration.
 *  - `paths` (`MemberPathWalk`) — the type a multi-hop `a.b.c` member walk lands on.
 *  - `text` (`RawSourceScan`) — the word-boundary scans over raw source bytes, the files the
 *    parser SKIPPED included.
 *  - `traits` (`TypeTraits`) — `@:rtti`, build-macro and abstract-`this`-rebinding closures.
 *
 * The layers are built in dependency order in the constructor and take exactly what they depend
 * on — the resolver, a sibling layer — never the index itself. Built once per run and queried by
 * rename / move ops and the type-aware checks; every cache any layer keeps is instance state on
 * that run-scoped object, never process-scoped.
 */
@:nullSafety(Strict)
@:allow(anyparse.query.SubtypeGraph)
@:allow(anyparse.query.MemberLookup)
@:allow(anyparse.query.StructuralTypes)
@:allow(anyparse.query.ValueNameBinding)
@:allow(anyparse.query.Unification)
@:allow(anyparse.query.StaticExtensions)
@:allow(anyparse.query.AbstractCasts)
@:allow(anyparse.query.AncestorTable)
final class SymbolIndex {

	/** The grammar kind a `class` declaration projects as. */
	private static final CLASS_DECL_KIND: String = 'ClassDecl';

	/** The grammar kind a `typedef` declaration projects as — the only member host whose members sit under an `Anon`. */
	private static final TYPEDEF_DECL_KIND: String = 'TypedefDecl';

	/** The grammar kind an `enum` declaration projects as: a value of it unifies with no other declaration (`Unification`). */
	private static final ENUM_DECL_KIND: String = 'EnumDecl';

	/** The grammar kind an `interface` declaration projects as: every supertype link it writes is an interface. */
	private static final INTERFACE_DECL_KIND: String = 'InterfaceDecl';

	/** `MemberInfo.visibility` of a member written `public` — the modifier as written. */
	private static final PUBLIC_VISIBILITY: String = 'public';

	/**
	 * The grammar kind an anonymous structure projects as, in BOTH a typedef body and a type expression.
	 * The decl kinds free of implicit-conversion / aliasing semantics — see `resolvesToPlainNominal`.
	 */
	private static final PLAIN_NOMINAL_KINDS: Array<String> = [CLASS_DECL_KIND, INTERFACE_DECL_KIND, ENUM_DECL_KIND];

	/**
	 * The name -> DECLARATION layer: which files declare a name, and which
	 * declaration a written type reference denotes in a file's scope.
	 */
	public final refs: TypeRefIndex;

	/** The INHERITANCE layer: subtype enumeration and supertype-closure proofs over the indexed `supertypes` edges. */
	public final subtypes: SubtypeGraph;

	/**
	 * The TYPING service over these declarations: the member and structural layers, and the answers it remembers keyed by
	 * declaration (`TypingService`).
	 */
	public final typing: TypingService;

	/** The receiver-PATH layer: the declared type source a multi-hop `a.b.c` member walk lands on. */
	public final paths: MemberPathWalk;

	/** The RAW-TEXT layer: word-boundary scans over source bytes, the files the parser SKIPPED included. */
	public final text: RawSourceScan;

	/** The type-TRAIT layer: `@:rtti`, build-macro and abstract-`this`-rebinding closures. */
	public final traits: TypeTraits;

	/** The VALUE-NAME layer: what a bare value name means at module level — a module field, or the statics imports bind. */
	public final values: ValueNameBinding;

	private final _files: Array<FileInfo>;
	private final _skipped: Array<String>;

	/**
	 * Per-file source text, retained so a subtype-ward body scan (`SubtypeGraph.subtypeReferencesField`)
	 * can inspect a subtype's raw declaration span for a backing-field reference.
	 */
	private final _sources: Map<String, String>;

	/**
	 * The declaration kinds whose members may declare an implicit conversion
	 * (`RefShape.underlyingThisTypeKinds` — Haxe's `abstract` and `enum abstract`). Resolved in the
	 * constructor because the query surface holds no plugin.
	 */
	private final _abstractKinds: Array<String>;

	/** The scope's THIRD-PARTY half (`resolutionLibs` / std paths), empty for an index over project sources alone. */
	private final _thirdParty: Map<String, Bool>;

	/** `GrammarPlugin.typeSyntax` of the grammar that built the index — see `typeSyntax`. */
	private final _typeSyntax: TypeSyntaxReader;

	/** The grammar that built the index, for an index over part of its files (`without`). */
	private final _plugin: GrammarPlugin;

	private function new(
		files: Array<FileInfo>, skipped: Array<String>, sources: Map<String, String>, plugin: GrammarPlugin, thirdParty: Map<String, Bool>
	) {
		_files = files;
		_skipped = skipped;
		_sources = sources;
		_plugin = plugin;
		_abstractKinds = plugin.refShape().underlyingThisTypeKinds ?? [];
		_thirdParty = thirdParty;
		_typeSyntax = plugin.typeSyntax;
		refs = new TypeRefIndex(files, skipped, sources, plugin);
		subtypes = new SubtypeGraph(files, sources, refs);
		typing = new TypingService(
			files, refs, subtypes, plugin.typeSyntax, plugin.refShape(), new BuildBranches(plugin, file -> sources[file])
		);
		paths = new MemberPathWalk(refs, typing.members, plugin.typeSyntax);
		traits = new TypeTraits(files, sources, refs);
		text = new RawSourceScan(files, skipped, sources, plugin, thirdParty, refs, traits);
		final shape: RefShape = plugin.refShape();
		values = new ValueNameBinding(
			refs, typing.ancestors, shape.execution?.enumConstructorKinds ?? [],
			(shape.bareConstructorTypeKinds ?? []).concat(shape.aliasingDeclKinds ?? []), files
		);
	}

	/**
	 * `typeSource` read as one type by the grammar that built this index (`GrammarPlugin.typeSyntax`), for a
	 * caller that holds the index but no plugin.
	 */
	public inline function typeSyntax(typeSource: String): Null<TypeSyntax> {
		return _typeSyntax(typeSource);
	}

	/** Every indexed file's `FileInfo`, in input order. */
	public inline function allFiles(): Array<FileInfo> {
		return _files.copy();
	}

	/**
	 * Whether `file` belongs to the scope's third-party half — a `resolutionLibs` or standard-library
	 * source rather than one of the project's own roots. Such a declaration is one view of the
	 * library among several: a target may override the file (`std/js/_std`) with a different one.
	 */
	public inline function isThirdParty(file: String): Bool {
		return _thirdParty.exists(file);
	}

	/** The `FileInfo` for `file`, or null when the file is not indexed. */
	public inline function fileInfo(file: String): Null<FileInfo> {
		return refs.fileNamed(file);
	}

	/** Files that failed to parse and were excluded from the index. */
	public inline function skippedFiles(): Array<String> {
		return _skipped.copy();
	}

	/**
	 * The index over every file of this one but `files`, parsed or skipped: what it answers is what this one would
	 * answer had those files never been in scope. The files' declarations are not parsed again.
	 */
	public function without(files: Array<String>): SymbolIndex {
		final sources: Map<String, String> = [ for (file => source in _sources) if (!files.contains(file)) file => source ];
		final thirdParty: Map<String, Bool> = [ for (file in _thirdParty.keys()) if (!files.contains(file)) file => true ];
		return new SymbolIndex(
			[ for (fi in _files) if (!files.contains(fi.file)) fi ], [ for (file in _skipped) if (!files.contains(file)) file ],
			sources, _plugin, thirdParty
		);
	}

	/**
	 * The Haxe standard-library declaration the written type reference `raw` (bare or dotted) PROVABLY denotes as `fromFile`
	 * would resolve it, over an index that spans the whole project (`RefactorSupport.projectIsComplete` — the caller's
	 * precondition, since only the host knows it), or null — the positive proof a rule needs before trusting what a std
	 * container's member MEANS (`length` as an element count). The declaration, not a yes: an alias (`import
	 * haxe.ds.StringMap as List;`) makes the written name another type's. Answered only when `raw` resolves from `fromFile` to
	 * exactly ONE declaration (`TypeRefIndex.resolveTypeRefAll`, so a simple name through the compiler's resolution order,
	 * which answers nothing wherever an import, alias, wildcard or ambient chain nothing can read could bind it), and that
	 * declaration's file lies under the auto-discovered std root (`StdResolver.isStdFile`) — not merely third-party, since a
	 * `resolutionLibs` library may declare `haxe.ui.List` or a root-package `List` of its own.
	 */
	public function stdDeclarationOf(raw: String, fromFile: String): Null<ResolvedType> {
		final info: Null<FileInfo> = fileInfo(fromFile);
		final found: Array<ResolvedType> = info == null ? [] : refs.resolveTypeRefAll(raw, info);
		return found.length == 1 && StdResolver.isStdFile(found[0].file.file) ? found[0] : null;
	}

	/**
	 * Whether `name` denotes ONE indexed TYPE as `fromFile` binds it (`resolveTypeRef`
	 * -> `TypeNameBinding`, the compiler's resolution order). Distinct
	 * from `declaringFiles`, which asks only whether the simple name is declared ANYWHERE.
	 *
	 * The question a reference resolver cannot answer on its own: the projection gives a type
	 * reference and a value read the same `IdentExpr` shape (`Event.ACTIVATE` and `trace(Event)`
	 * differ only in the parent node), so telling them apart needs the index. False when
	 * `fromFile` is not indexed, or the name resolves to no type or to several.
	 */
	public function declaresTypeInScope(name: String, fromFile: String): Bool {
		final host: Null<FileInfo> = refs.fileNamed(fromFile);
		return host != null && refs.resolveTypeRef(name, host) != null;
	}

	/**
	 * The import path that names `typeName`, when EXACTLY ONE file
	 * declares it: the file's `module` when the type is the module's
	 * main type, else `module + '.' + typeName` (a sub-type). Null when
	 * zero or more than one file declares it — the path is ambiguous and
	 * a move cannot pick one without more context.
	 */
	public function importPathOf(typeName: String): Null<String> {
		final declarers: Array<FileInfo> = refs.declaringFiles(typeName);
		if (declarers.length != 1) return null;
		final file: FileInfo = declarers[0];
		final type: Null<TypeDeclInfo> = file.types.find(t -> t.name == typeName);
		return type == null ? null : ModuleScan.pathOfDecl(file, type);
	}

	/**
	 * EVERY import path under which `typeName` is declared in this index, main types and secondary
	 * (sub-module) ones alike — `Position` yields both `anyparse.runtime.Span.Position` and
	 * `haxe.macro.Expr.Position` when the resolution scope carries the standard library.
	 *
	 * The ambiguity-refusing `importPathOf` is the right answer for a caller holding only a simple
	 * name, but a caller that also holds the compiler's HYBRID spelling (`anyparse.runtime.Position`)
	 * can disambiguate with it, and needs the candidates to do so.
	 */
	public function importPathsOf(typeName: String): Array<String> {
		final out: Array<String> = [];
		for (file in refs.declaringFiles(typeName)) {
			final type: Null<TypeDeclInfo> = file.types.find(t -> t.name == typeName);
			if (type == null) continue;
			final path: String = ModuleScan.pathOfDecl(file, type);
			out.pushUnique(path);
		}
		return out;
	}

	/**
	 * Files that import the module `modulePath` — an `ImportInfo` whose
	 * path equals `modulePath` (the main type / module itself) OR
	 * starts with `modulePath + '.'` (a sub-type of the module, e.g.
	 * `anyparse.query.Refs.RefHit` for module `anyparse.query.Refs`).
	 *
	 * `Import`, `Alias` and `Using` kinds are considered: each carries a
	 * dotted path whose prefix can be compared. `Wild` (`pkg.*`) is
	 * skipped — its `raw` is a package-prefix glob, not a module path,
	 * so prefix-matching it against a module path is a different
	 * predicate left for a future package-prefix query.
	 *
	 * The path compared is `pathImportedBy`, not `raw`: for an `Alias`
	 * statement `raw` is the ALIAS, so a file that reaches the module ONLY
	 * through `import a.b.C as D;` answered as no importer at all, and
	 * `apq move` stranded exactly that file on a module that no longer
	 * defined the type. A statement whose path did not decode carries no
	 * path and is not matched.
	 */
	public function filesImportingModule(modulePath: String): Array<FileInfo> {
		final prefix: String = '$modulePath.';
		inline function under(imported: String): Bool return imported == modulePath || imported.startsWith(prefix);
		return _files.filter(f -> f.imports.exists(imp -> {
			final path: Null<String> = pathImportedBy(imp);
			imp.kind != ImportKind.Wild && path != null && under(path);
		}));
	}

	/**
	 * The single declaring file + decl span of the type named `typeName`, or null when
	 * zero or more than one file declares it (ambiguous — a write-confinement query
	 * cannot pin a unique decl range and must bail). The decl span is the type's full
	 * source range, used to tell an internal write from an external one.
	 */
	public function declarationSiteOf(typeName: String): Null<{ file: String, span: Span }> {
		final declarers: Array<FileInfo> = refs.declaringFiles(typeName);
		if (declarers.length != 1) return null;
		final f: FileInfo = declarers[0];
		final t: Null<TypeDeclInfo> = f.types.find(td -> td.name == typeName);
		return t == null ? null : { file: f.file, span: t.span };
	}

	/**
	 * Whether `file` EXPLICITLY imports the name `name` as a static member — `import pkg.Type.name;`
	 * or an aliased `import pkg.Type.other as name;`. POSITIVE evidence that a bare `name` written in
	 * that file binds globally, and deliberately not the same kind of claim as
	 * `typeProvablyLacksMember`: that one proves no ancestor DECLARES the name, and declaration
	 * absence is precisely what a `@:build` / `@:autoBuild` macro undoes by adding members that appear
	 * in no source text. An import is written in the file and no macro can conjure one, so this answer
	 * survives a macro-extended closure.
	 *
	 * A wildcard `import pkg.Type.*;` answers FALSE — it introduces names this index cannot enumerate,
	 * so no individual one is proven. A `using` answers false too: a static extension is reachable
	 * only as `receiver.name()`, never as a bare `name`.
	 */
	public function fileImportsMemberName(file: String, name: String): Bool {
		final host: Null<FileInfo> = refs.fileNamed(file);
		if (host == null) return false;
		// An AMBIENT source's static import binds the bare name here exactly as one written in the file
		// would, and the answer is read as a veto, so the two lists answer as a union.
		function binds(imports: Array<ImportInfo>): Bool {
			for (imp in imports) switch imp.kind {
				case ImportKind.Import:
					if (SourceText.lastSegment(imp.raw) == name) return true;
				case ImportKind.Alias:
					if (imp.alias == name) return true;
				case ImportKind.Wild, ImportKind.Using:
			}
			return false;
		}
		return binds(host.imports) || host.ambientImports.exists(g -> binds(g.imports));
	}

	/**
	 * Whether `typeName` resolves in the index to EXACTLY ONE declaration and that
	 * declaration is a PLAIN nominal type — a class, interface or enum. Excludes
	 * abstracts (their implicit `@:from` / `@:to` conversions and operator overloads
	 * make a value's RUNTIME behaviour depend on its STATIC type, so changing a
	 * binding's declared type can change semantics even though it compiles) and
	 * typedefs (which may alias an abstract or `Dynamic`). An unresolved name — a
	 * stdlib or out-of-scope type — yields false: not provable, so not eligible.
	 * The green-light gate of the `avoid-dynamic` local narrowing.
	 */
	public function resolvesToPlainNominal(typeName: String): Bool {
		final ds: Array<TypeDeclInfo> = refs.declsNamed(typeName);
		return ds.length == 1 && PLAIN_NOMINAL_KINDS.contains(ds[0].kind);
	}

	/**
	 * Whether the WRITTEN type name `typeName` resolves in the index to EXACTLY ONE declaration free
	 * of IMPLICIT CONVERSION — a plain nominal, or an abstract no member of which carries the grammar's
	 * `@:from` and which no build macro can extend with one. A dotted `typeName`
	 * is resolved as a PATH and a bare one by simple name; a module-relative
	 * SUB-type path (`Mod.Sub`) resolves as neither and is refused, since only a bare name or a full
	 * path to a module's MAIN type has a declaration to match.
	 *
	 * Looser than `resolvesToPlainNominal` by exactly the abstracts that convert nothing, and the
	 * difference is what a signature rewrite needs: moving a type from a cast into a parameter makes
	 * conversion fire on the CALL SITE's static argument type, so an abstract with a conversion member
	 * would start running code the top type never ran. A header `from X` clause generates no code and
	 * does not disqualify. A typedef may alias a converting type, and an unresolved name is not
	 * provable: both yield false.
	 */
	public function resolvesToConversionFreeType(typeName: String): Bool {
		// A written path is resolved AS a path: a plain `Foo` in scope names a different declaration
		// from `pk.Foo`, and reducing the written form to its last segment would let one vouch for
		// the other.
		final ds: Array<TypeDeclInfo> = typeName.indexOf('.') < 0
			? refs.declsNamed(typeName)
			: refs.resolveQualifiedRefAll(typeName).map(resolved -> resolved.type);
		if (ds.length != 1) return false;
		final decl: TypeDeclInfo = ds[0];
		// `hasBuild` disqualifies an abstract outright: the macro can add the `@:from` the member scan
		// never sees, so the absence of one in the source proves nothing about the compiled type.
		return PLAIN_NOMINAL_KINDS.contains(decl.kind)
			|| (_abstractKinds.contains(decl.kind) && !decl.hasBuild && !decl.members.exists(m -> m.isImplicitConversion));
	}

	/**
	 * The unanimous type-parameter arity of every indexed declaration named
	 * `typeName` (simple name), or null when the name is undeclared or the
	 * declarations disagree — an ambiguous arity must never prove non-genericity.
	 */
	public function typeParamArityOf(typeName: String): Null<Int> {
		var arity: Null<Int> = null;
		for (f in _files) for (t in f.types) if (t.name == typeName) {
			if (arity == null)
				arity = t.typeParamArity;
			else if (arity != t.typeParamArity)
				return null;
		}
		return arity;
	}

	/**
	 * The retained raw source text of an indexed `file`, or null when the file is
	 * not in this index's scope. Lets a consumer parse a declaring file it located
	 * via `declaringFiles` / `resolveTypeRef` (e.g. `prefer-arrow-callback`
	 * extracting a callee's parameter signature) without re-reading the disk.
	 */
	public function sourceOf(file: String): Null<String> {
		return _sources[file];
	}

	/**
	 * EVERY declaration a WRITTEN type reference resolves to against `fromFile`'s
	 * import scope — the multi-candidate counterpart of `resolveTypeRefFrom` for a
	 * consumer that can tolerate ambiguity by AGREEMENT (e.g. `prefer-arrow-callback`
	 * accepting two same-module declarations — a vendored std fork next to the real
	 * std — when every candidate yields the same verdict). Empty when `fromFile` is
	 * not indexed or nothing matches.
	 */
	public function resolveTypeRefsFrom(raw: String, fromFile: String, ?at: Int): Array<{ file: FileInfo, type: TypeDeclInfo }> {
		final fi: Null<FileInfo> = fileInfo(fromFile);
		return fi == null ? [] : refs.resolveTypeRefAll(raw, fi, at);
	}

	/**
	 * Whether the written type reference `path` PROVABLY denotes, as `fromFile` resolves it, the std type its last segment
	 * names: `stdDeclarationOf` under its precondition, so a run that does not index the whole project proves nothing.
	 */
	public function denotesStdType(path: String, fromFile: String): Bool {
		return stdDeclarationOf(path, fromFile)?.type.name == SourceText.lastSegment(path) && RefactorSupport.projectIsComplete(_plugin);
	}

	/**
	 * The dotted MODULE PATH an import statement names — `imp.raw` for every kind except
	 * `Alias`, whose `raw` is the ALIAS the statement binds and whose path lives in
	 * `aliasTarget`, the node's `target` slot. Null only for an alias node that carries no target. Distinct from
	 * `importPathOf`, which answers about a TYPE: the path some other file would import it by.
	 *
	 * That null is read in OPPOSITE directions by the consumers: comparing it to a path makes
	 * `filesImportingModule` omit the file and `MoveSymbol`s cross-package gate refuse (both withhold),
	 * while `MoveSymbol`s importer loop then leaves that file unrepointed and `duplicate-import`s `?? raw`
	 * fallback keys two such aliases alike. The grammar's alias declaration always fills the slot (its
	 * `@:queryTarget` field is mandatory), so only a node a plugin builds by hand can reach it.
	 *
	 * The one seat of the MODULE-PATH question — not of every question about an import. A rule
	 * asking about the BOUND NAME (`unused-import`, `redundant-import`) is right to read `raw`,
	 * which for an alias is exactly the name it binds; those are deliberately left alone. What
	 * reading `raw` cannot answer is "which module does this statement name", and every consumer
	 * that asked it that way got it wrong differently: `filesImportingModule` did not list
	 * an alias importer at all, `MoveSymbol` left it unrepointed and separately mistook its
	 * own statement for a fully-qualified code reference, and `duplicate-import` keyed both
	 * branches of `#if js import p.A as U; #else import p.B as U; #end` as one import and
	 * deleted the second — while its own doc says two imports are duplicates only when the
	 * module PATH matches, which is exactly what `raw` is not here.
	 */
	public static inline function pathImportedBy(imp: ImportInfo): Null<String> {
		return imp.kind == ImportKind.Alias ? imp.aliasTarget : imp.raw;
	}

	/**
	 * Parse every `(file, source)` entry through `plugin.parseFile` and
	 * build the index. A file whose parse throws is recorded in
	 * `skippedFiles()` and EXCLUDED from the index — `build` never
	 * throws. The file basename (the path tail sans `.hx`) drives the
	 * module path and the `isMain` flag for each type, mirroring
	 * `CrossRename`'s parse-each-file pattern.
	 *
	 * `thirdPartyFiles` partitions the scope: those paths are a `resolutionLibs` / std half that
	 * the project depends ON, never the other way round, so a per-owner question can drop them
	 * (`RawSourceScan.admits`). Omit it for an index over project sources alone — every file then
	 * counts for every owner, which is what an unpartitioned index has always answered.
	 *
	 * `records` are the declaration records the run already holds, which its indexes share; without them the index
	 * holds its own.
	 */
	public static function build(
		files: Array<{ file: String, source: String }>, plugin: GrammarPlugin, ?thirdPartyFiles: Array<String>, ?store: ProjectParseStore,
		?records: DeclarationRecords
	): SymbolIndex {
		final extracted: { files: Array<FileInfo>, skipped: Array<String>, sources: Map<String, String> } = SymbolIndexBuilder.extract(
			files, plugin, store, records
		);
		final thirdParty: Map<String, Bool> = [ for (file in thirdPartyFiles ?? []) file => true ];
		return new SymbolIndex(extracted.files, extracted.skipped, extracted.sources, plugin, thirdParty);
	}

	/**
	 * The MODULE portion of a dotted import path — see `SymbolIndexBuilder.moduleOf`, which
	 * owns the implementation. Kept here because the index's own callers reach it as
	 * `SymbolIndex.moduleOf`.
	 */
	public static function moduleOf(path: String): String {
		final segments: Array<String> = path.split('.');
		final out: Array<String> = [];
		for (segment in segments) {
			out.push(segment);
			if (segment.length > 0 && SourceText.isUpperInitial(segment)) return out.join('.');
		}
		return path;
	}

	/**
	 * Every non-private top-level type name each MODULE declares, keyed by module path.
	 *
	 * The set a statement naming a module brings into scope, built once per run because the question
	 * is asked per statement per file. A module-`private` type is left out: it is visible by simple
	 * name only inside its own module, so counting it would invent a binding the compiler refuses.
	 */
	public static function publicTypesByModule(index: SymbolIndex): Map<String, Array<String>> {
		final out: Map<String, Array<String>> = [];
		for (info in index.allFiles()) out[info.module] = [ for (t in info.types) if (!t.isPrivate) t.name ];
		return out;
	}

	/**
	 * Every simple TYPE name `imp` brings into scope, or null when that set cannot be established.
	 *
	 * A statement naming a MODULE binds every type the module declares, not only the leaf — checked
	 * against the compiler, which resolved a governed module's own same-package `Oth` to a SIBLING of
	 * the imported `Mod` nobody had named. A path naming one type inside a module binds only that type, a static-field
	 * path no type, an alias only the alias, and a wildcard no name a caller can enumerate — which is not the
	 * same as an unknown set, since a wildcard is outranked by every explicit statement anyway.
	 *
	 * NULL is the answer for a statement naming a MODULE `publicTypes` does not carry: the names are
	 * unknown, and a caller deciding what a name means must refuse rather than fall back to the leaf.
	 */
	public static function namesBoundBy(imp: ImportInfo, publicTypes: Map<String, Array<String>>): Null<Array<String>> {
		final leaf: String = SourceText.lastSegment(imp.raw);
		switch imp.kind {
			case ImportKind.Wild:
				return [];
			case ImportKind.Alias:
				return [imp.alias ?? imp.raw];
			case _:
		}
		// Past its module, by the compiler's case rule, a path names at most ONE type — a sub-type, or a static
		// field, which binds none — whether or not the index holds the module: a module a build macro makes
		// has no file to read. Only a path naming the module itself needs the module's type set.
		final rest: Null<Array<String>> = TypeNameBinding.splitPath(imp.raw)?.rest;
		return if (rest == null || rest.length == 0)
			publicTypes[imp.raw]
		else if (rest.length == 1 && SourceText.isUpperInitial(leaf))
			[leaf]
		else
			[];
	}

	/**
	 * Whether `imp` binds ANY of `names` — the question a search for the statement that would decide
	 * one of them asks.
	 *
	 * An unknown name set reads as a HIT: a caller running this search is looking for a reason to
	 * refuse, and "the names this statement binds could not be established" is one.
	 */
	public static function bindsAnyOf(imp: ImportInfo, names: Array<String>, publicTypes: Map<String, Array<String>>): Bool {
		final bound: Null<Array<String>> = namesBoundBy(imp, publicTypes);
		return bound == null || bound.exists(name -> names.contains(name));
	}

	/** The dotted path of the declaration `r` — its package, then its name — the form a grant or a message names a type by. */
	public static function typePath(r: ResolvedType): String {
		return r.file.pkg == '' ? r.type.name : '${r.file.pkg}.${r.type.name}';
	}

}
