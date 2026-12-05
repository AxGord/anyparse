package anyparse.grammar.haxe.decl;

import anyparse.grammar.haxe.meta.HxMetadata;

/**
 * A single enum constructor with optional leading metadata.
 *
 * Wraps `HxEnumCtor` (the `ParamCtor` / `SimpleCtor` dispatch enum) with
 * one preceding Star of metadata tags (`@:kw('public')`, `@:foo(1)`,
 * `@:meta`, ...). This is the exact `HxMemberDecl` to `HxClassMember`
 * relationship applied at the enum-body level: `HxEnumDecl` iterates
 * this wrapper so the metadata prefix is parsed once before the
 * constructor-kind dispatch — no redundant re-parsing on failed
 * branches. The sister of `HxAnonMember` at the anon-struct level.
 *
 * Unlike `HxMemberDecl` there is no `modifiers` Star: enum constructors take no
 * `public` / `static` access modifiers, so only the metadata gap needs closing.
 *
 * ω-orphan-prefix-decl: `ctor` is `@:optional @:absentOn('}')` for the same
 * reason `HxMemberDecl.member` is — `enum E { #if sys #end }` puts the whole
 * region in `meta` and leaves the constructor facing the body `}`. Enum scope
 * needed no new mechanism, only the existing one applied here.
 *
 * `meta` carries no `@:lead` / `@:trail` / `@:sep`; it uses the
 * try-parse termination mode (loop attempts an element each iteration,
 * breaks when the next token is not `@`). `@:tryparse` is stated
 * explicitly because the Trivia-mode path requires one of `@:trail`,
 * `isLastField`, or `@:tryparse` to pick a termination mode.
 *
 * `@:trivia` enables per-element trivia capture (leading comments,
 * trailing comment, blank-line and single-newline markers) — the same
 * channel `HxMemberDecl.meta` / `HxAnonMember.meta` use so `@:meta`
 * followed by a newline before the constructor round-trips.
 *
 * The common no-metadata case yields an empty `meta` Star, so the
 * per-branch `@:trail(';')` on `HxEnumCtor.ParamCtor` / `SimpleCtor`
 * and the close-peek Star on `HxEnumDecl.ctors` behave exactly as
 * before — same transparency property `HxAnonMember` has over
 * `HxAnonField.VarField` / `FinalField`.
 */
@:peg typedef HxEnumMember = {

	@:trivia
	@:tryparse
	@:fmt(metaLineEndSimple('metadataIsSimple'), metaLineEndShort('metadataIsShort'), metaLineEndInlineMax('metadataInlineMaxLength'),
		metaLineEndWeight('metadataWeight', 'metadataInlineMaxWeight'), metaLineEndRunMax('metadataRunMaxWeight'))
	@:fmt(metaLineEndPolicy('metadataOtherLineEnd'))
	var meta: Array<HxMetadata>;

	@:optional
	@:absentOn('}')
	@:fmt(bareRefSepWhenPresent, keepBlankAfterStarCtor('meta', 'Conditional'))
	var ctor: Null<HxEnumCtor>;

}
