package anyparse.query;

using anyparse.util.Groups;
using Lambda;

import anyparse.check.scan.CheckScan;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.runtime.Span;

/**
 * The grammar's MEMBER vocabulary and the walk that reaches members. Which projected node
 * kinds declare a member, which of those hold data rather than a body, which are enum
 * constructors, which hide their own names; which nodes can HOST a member declaration and how
 * a walk descends to them; and which kinds a modifier / metadata prefix run is made of.
 *
 * The kind SETS are `public static final` on purpose: they are the vocabulary itself, and a
 * consumer that needs to test membership against one of them (rather than ask a predicate)
 * must be able to read it rather than respell it.
 *
 * The tail of the module is the kind-agnostic shape questions over an arbitrary subtree —
 * `subtreeContainsKind`, `structurallyEqual`, `sameSource`, `indexNodesByKind`. They sit here
 * because they are the same layer: a question answered by reading node KINDS and nothing else.
 */
@:nullSafety(Strict) final class MemberKinds {

	/**
	 * DATA-field member kinds — a member that HOLDS a value rather than a function body.
	 * Separated from the function kinds because several questions are only meaningful for
	 * one half: a language may forbid an instance data field where it allows an instance
	 * method (Haxe's `abstract`), and a move that carries a data field carries its
	 * initializer while a moved method carries none.
	 */
	public static final DATA_FIELD_KINDS: Array<String> = ['VarMember', 'FinalMember', 'VarField', 'FinalField'];

	/**
	 * The METHOD kinds a type body declares: `FnMember` and the `final` method form `FinalModifiedMember`. The one answer to
	 * "is this member a method"; a reader that tests `FnMember` alone silently drops every `final function`.
	 */
	public static final METHOD_KINDS: Array<String> = ['FnMember', 'FinalModifiedMember'];

	/**
	 * Every member kind a type body can declare that is not a constructor — the data fields above
	 * plus the function forms. Built from `DATA_FIELD_KINDS` so the two are each other's complement
	 * by construction: a kind added to one can no longer go missing from the other. Its name reads
	 * narrower than it is; `isDataFieldKind` is the test for the data half alone.
	 *
	 * A binding whose decl node carries one of these kinds is a class MEMBER, not a local, and that
	 * is the question the two scope-correct refactoring ops ask through `isFieldMemberKind`: `Rename`
	 * gates `this.<name>` augmentation on it (`nodeAtFromIsFieldMember`), and `Inline` refuses to
	 * inline a free identifier that resolves to one, because it may be a property getter.
	 * `FinalModifiedMember` is the `final` METHOD form (`final function f()`); the query projection
	 * surfaces its name off the inner `HxFinalModifierMember.fn`, so it is a member like `FnMember`
	 * for `this.<name>` purposes.
	 *
	 * That second paragraph is the doc this list once LOST: an insert put two newly-documented
	 * constants between it and this declaration, so it went on to lead a different constant and
	 * eventually rode into another module with it, describing a kind set nobody could reach it from.
	 * `CanonicalEdit.docSplittingEdit` refuses that insert shape today; the pin is
	 * `unit.query.DocOwnerGuardSliceTest.testTheInsertThatStrandedFieldMemberKindsIsRefused`.
	 */
	public static final FIELD_MEMBER_KINDS: Array<String> = DATA_FIELD_KINDS.concat(METHOD_KINDS).concat(['FnField']);

	/**
	 * Function-declaration kinds — class methods (`FnMember`, plus the
	 * `final` method form `FinalModifiedMember`) and named local functions
	 * (`LocalFnStmt`). All expose their parameter list as the leading
	 * `Required` / `Optional` children of the decl node. Shared by
	 * `AddParam`, `ExtractVar`, and `ChangeSig` so the three operations
	 * recognise the same set of function declarations. A `final` method's
	 * name is surfaced by the query projection (off the inner
	 * `HxFinalModifierMember.fn`), so it resolves through `resolveCursorNode`
	 * / `innermostWhere` exactly like a plain method.
	 */
	public static final FN_DECL_KINDS: Array<String> = METHOD_KINDS.concat(['LocalFnStmt']);

	/**
	 * The grammar decl-node kinds that count as a top-level type
	 * declaration in their PLAIN (non-`final`) shape. A `final class`'s
	 * named node is a `ClassForm` — NOT in this list — so callers that
	 * need to recognise a final class must go through `typeDeclOf`, which
	 * handles the `FinalDecl` wrapper, or, meeting the named node itself,
	 * `isTypeDeclKind`. Shared by `SymbolIndex`,
	 * `CrossRename`, and `MoveSymbol`.
	 */
	public static final TYPE_DECL_KINDS: Array<String> = [
		'ClassDecl',
		'AbstractClassDecl',
		'InterfaceDecl',
		'EnumDecl',
		'EnumAbstractDecl',
		'TypedefDecl',
		'AbstractDecl'
	];

	/**
	 * The sibling node kinds `@:meta` annotations project to: `Meta` for the
	 * paren-less `@:name`, `MetaCall` for `@:name(args)`, `PlainMeta` for the
	 * verbatim raw catch-all (mirrors the grammar's `metaShape().metaKinds`).
	 * Shared by `MODIFIER_META_KINDS` and the ops that must skip a leading meta
	 * run (e.g. MoveMember's visibility promotion).
	 */
	public static final META_KINDS: Array<String> = ['Meta', 'MetaCall', 'PlainMeta'];

	/** The grammar kind a dotted member access projects as — one link of a receiver chain. */
	public static final FIELD_ACCESS_KIND: String = 'FieldAccess';

	/** The grammar kind a bare identifier projects as — the root of a receiver chain. */
	public static final IDENT_EXPR_KIND: String = 'IdentExpr';

	/**
	 * Sibling node kinds a declaration's modifiers and metadata project to — emitted BEFORE the
	 * decl they modify (`public static function` is `(Public)(Static)(FnMember)`; annotations are
	 * the `META_KINDS` forms). `declGroupSpan` folds a run of these plus the decl into one logical
	 * element so a structural edit treats the whole `[@:meta modifiers… decl]` as a unit, not the
	 * decl keyword alone. The member-level `abstract` modifier (Haxe 4.2 abstract classes)
	 * projects as its own `(Abstract)` sibling and IS here. `final` is NOT — it WRAPS its decl
	 * (`FinalDecl` / `FinalModifiedMember` / `FinalMember`) instead of projecting to a separate
	 * sibling.
	 *
	 * The AUTHORITY for the modifier half is the grammar's own `RefShape.modifierKinds`
	 * (`HaxeNamingSupport.MOD_KIND_TO_NAME`'s key set, whose doc calls them "the kinds a
	 * leading-run walk crosses without ending the run"). This list is a hand-copy of it, kept
	 * because neither `declGroupSpan` nor `declRunStart` ACCEPTS a shape — NOT because their
	 * callers lack one: several already hold a `RefShape` or a plugin, and threading one through
	 * is a thirteen-call-site change.
	 *
	 * A hand-copy DRIFTS. `Overload` (`overload function f()`, carried by all three modifier
	 * enums — `HxMemberModifier`, `HxModifier`, `HxCondModPrefix`) was declared by the grammar and
	 * missing here, so a run stopped at the `overload` keyword and every consumer of the folded
	 * span truncated there: `remove-element` on a member left the leftover modifiers standing and
	 * the next declaration silently absorbed them (`extern overload public function keep()`), at
	 * rc 0 with a file that still parses.
	 * `ModifierKindSeamTest.testEveryModifierSeamKindIsADeclPrefixSibling` now re-asserts the
	 * inclusion against the live plugin shape, so the next modifier a grammar enum gains fails a
	 * test rather than a user's file.
	 */
	public static final MODIFIER_META_KINDS: Array<String> = META_KINDS.concat([
		'Public',
		'Private',
		'Static',
		'Inline',
		'Override',
		'Macro',
		'Extern',
		'Dynamic',
		'Abstract',
		'Overload'
	]);

	/**
	 * The grammar kind a block-level `#if … #end` region projects as - the
	 * host of a conditional-modifier prefix (`isConditionalModifierRegion`).
	 */
	public static final CONDITIONAL_REGION_KIND: String = 'Conditional';

	/**
	 * The bare DECLARATION-STARTING keyword kinds a conditional region may contribute to the
	 * declaration after its `#end`, mirroring `RefShape.condDeclPrefixKeywordKinds` (Haxe `EnumKw`
	 * / `AbstractKw` / `FinalKw`, the `@:kw` arms of `HxCondDeclPrefix`). Each can itself introduce
	 * a type, so the grammar captures it as a bare token INSIDE the region rather than letting the
	 * parser commit to a whole declaration there — which is why it is neither a
	 * `MODIFIER_META_KINDS` sibling nor an annotation, and why an annotation-and-modifier-only test
	 * reads `#if (haxe_ver >= 4.2) enum #else @:enum #end` as a declaration of its own.
	 *
	 * A hand-copy for the same reason `MODIFIER_META_KINDS` above is one — neither
	 * `declGroupSpan` nor `declRunStart` accepts a shape — and guarded the same way, by
	 * `ModifierKindSeamTest.testEveryCondDeclPrefixKeywordIsADeclPrefixSibling`, which asks the
	 * predicate over the live `RefShape` rather than comparing two lists.
	 *
	 * The widening reaches every `declGroupSpan` consumer, and for one of them it is a behaviour
	 * CHANGE rather than a repair: `replace-node --select 'AbstractDecl:E'` overwrites the region
	 * too. That is the documented `replace-node` contract — its span covers the whole declaration
	 * including its leading modifiers — applied to one more shape, and the read now agrees with it:
	 * `Cli.resolveNodeLineBounds` folds the printed window through `declGroupSpan` in `Patch`'s own
	 * order, so a replacement copied out of `source --select` carries the `enum` of `enum abstract`
	 * instead of silently dropping it. `ast --select` / `ast --at` fold the same way now: their
	 * `--source` window is computed in `Cli.sourceWindows` and handed to `SourceSlice`, which keeps
	 * its span-only contract — WHICH span is the caller's decision. `refs` / `uses` `--source`
	 * deliberately stay on the bare hit span, and `SourceSlice`'s own doc says why: a hit is an
	 * occurrence in a listing rather than a node the caller addressed.
	 */
	public static final COND_DECL_PREFIX_KEYWORD_KINDS: Array<String> = ['EnumKw', 'AbstractKw', 'FinalKw'];

	/** The grammar kind a `typedef` projects as — the only member host whose members sit under an `Anon`. */
	private static final TYPEDEF_DECL_KIND: String = 'TypedefDecl';

	/** The grammar kind an anonymous structure projects as, in BOTH a typedef body and a type expression. */
	private static final ANON_KIND: String = 'Anon';

	/** The kind a `final class` names itself by, under its `FinalDecl` wrapper: the one type declaration `TYPE_DECL_KINDS` leaves out. */
	private static final FINAL_CLASS_KIND: String = 'ClassForm';

	/** The grammar kind an `enum` projects as: a type whose body declares constructors, never a method. */
	private static final ENUM_DECL_KIND: String = 'EnumDecl';

	/**
	 * Whether `kind` is one of the modifier / metadata siblings a declaration projects BEFORE itself
	 * (`MODIFIER_META_KINDS`). Address resolution asks this to walk a bare line number past a
	 * `public static` prefix onto the declaration the line actually declares.
	 */
	public static inline function isModifierOrMetaKind(kind: String): Bool {
		return MODIFIER_META_KINDS.contains(kind);
	}

	/** Is `kind` a class-member declaration (field / method)? */
	public static inline function isFieldMemberKind(kind: String): Bool {
		return FIELD_MEMBER_KINDS.contains(kind);
	}

	/** Is `kind` a member that HOLDS a value — a data field rather than a method? */
	public static inline function isDataFieldKind(kind: String): Bool {
		return DATA_FIELD_KINDS.contains(kind);
	}

	/** Is `kind` a method a type body declares (`METHOD_KINDS`), the `final` form included? */
	public static inline function isMethodKind(kind: String): Bool {
		return METHOD_KINDS.contains(kind);
	}

	/**
	 * Is `kind` a type declaration's NAMED node: one of `TYPE_DECL_KINDS`, or the `ClassForm` of a `final class`. The test for a
	 * reader that meets the named node itself (a walk's child, an outline or `hxq changed` row); a reader holding the
	 * `FinalDecl` wrapper goes through `RefactorSupport.typeDeclOf`.
	 */
	public static inline function isTypeDeclKind(kind: String): Bool {
		return TYPE_DECL_KINDS.contains(kind) || kind == FINAL_CLASS_KIND;
	}

	/**
	 * The one answer to "is this a type declaration that hosts methods": every named type declaration but an enum and a
	 * typedef, whose bodies declare constructors and structure fields. A plain, abstract and final class, an interface, an
	 * abstract and an enum abstract all count alike.
	 */
	public static inline function isMethodHostKind(kind: String): Bool {
		return isTypeDeclKind(kind) && kind != ENUM_DECL_KIND && kind != TYPEDEF_DECL_KIND;
	}

	/**
	 * Whether `kind` declares a member. `isFieldMemberKind` plus the enum constructors and
	 * the three conditional member forms `HxClassMember` dispatches BEFORE their plain
	 * twins (`var x … #if … ;`, `function #if a f #else g #end`, a `#if` splice at member
	 * scope). Each of those carries a signature and a body like any member, so a walk
	 * looking for member HOSTS has to recognise them or it descends into one.
	 */
	public static inline function isMemberDeclKind(kind: String): Bool {
		return isFieldMemberKind(kind) || isEnumConstructorKind(kind) || kind == 'VarSemiCondInitMember' || isOpaqueMemberKind(kind);
	}

	/**
	 * Is `kind` an ENUM CONSTRUCTOR — a member whose NAME the enum's declaration binds into every
	 * scope the enum itself reaches, so that `case A(x)` names it with the enum nowhere in sight?
	 *
	 * The distinction a member-name scan cannot make for itself once the constructors are in the
	 * index (`isMemberDeclKind` above is what puts them there, so that `unused-import` keeps a bare
	 * `import pkg.Enum;` alive for a file that only uses them). `MoveSymbol` needs the other half:
	 * a file that only ever spells `A` still loses the type when the enum leaves the module it
	 * imported, so the constructors have to join the name scan that decides whether a module
	 * statement still owes that file anything (`Unknown identifier : A` on
	 * `Pony/pony/ServiceProvider.hx` after `OrState` left `pony.Or`, compile-proved both ways).
	 */
	public static inline function isEnumConstructorKind(kind: String): Bool {
		return kind == 'SimpleCtor' || kind == 'ParamCtor';
	}

	/**
	 * Whether `kind` is a member form a scan collecting declared members cannot read: a `#if` region
	 * spliced at member scope (`CondSpliceMember`, or `CondClosedMember` when the
	 * region is complete at its `#end`), a `function` whose name is itself a region
	 * (`CondNameFnMember`) and a `function` whose signature closes inside a region (`CondSigFnMember`).
	 * They are blind for DIFFERENT reasons — `CondSpliceMember` is raw in the grammar itself
	 * (`HxCondSharedBodyMember` swallows the whole region as `HxCondSpliceRaw`); `CondNameFnDecl` models
	 * the region structurally as `HxConditionalFnName {cond, name, elseifs, elseName}` and only the QUERY
	 * PROJECTION drops it to a single child, keeping the then-name and losing every `#else` / `#elseif`
	 * name; `CondSigFnMember` keeps its name but is no member-declaration kind, its parameters and return
	 * type being one raw capture. Either way a scan collecting declared names reads the member as declaring
	 * nothing. `VarSemiCondInitMember` is deliberately NOT here: only its INITIALIZER is guarded, its name
	 * sits outside the region and IS exposed.
	 *
	 * The blindness is invisible to a re-parse gate, because a duplicate declaration is a SEMANTIC
	 * error — so `AddMember` refuses a host carrying one of these, and refuses a member text that is
	 * one, rather than trusting the empty answer. The other member-writing ops do NOT yet: the ops
	 * routed through `MemberBranchScan.declaresMemberNamed` (`CrossRenameMember`, `EncapsulateField`,
	 * `ExtractConstant`) filter on `isFieldMemberKind` alone and stay blind to all three kinds.
	 */
	public static inline function isOpaqueMemberKind(kind: String): Bool {
		return kind == 'CondNameFnMember' || kind == 'CondSigFnMember' || kind == 'CondSpliceMember' || kind == 'CondClosedMember';
	}

	/**
	 * Whether a walk looking for member declarations should descend from a `parentKind`
	 * node into a `childKind` one. Split out of `eachMemberHost` for a walk that threads
	 * its own state down the tree (`unused-private` carries an `extends` flag) and so
	 * cannot delegate the recursion itself — the pruning knowledge still lives here.
	 */
	public static inline function descendsToMemberHost(parentKind: String, childKind: String): Bool {
		return !isMemberDeclKind(childKind) && (parentKind == TYPEDEF_DECL_KIND || childKind != ANON_KIND);
	}

	/**
	 * Expression roots that are SELF-DELIMITING — the grammar's atoms plus its grouping node. No
	 * operator outside one can bind into it, so substituting such an expression into an arbitrary
	 * context needs no parentheses.
	 *
	 * The narrow half of the pair: a caller that only ever meets side-effect-free roots (an
	 * inline-VARIABLE initializer, which is gated on `sideEffectFreeExprKinds` first) can never
	 * see a call, a field read or a `new`, so widening it to `parenFreeRootKinds` would only add
	 * members it cannot reach.
	 */
	public static inline function atomicRootKinds(shape: RefShape): Array<String> {
		return withGroupingKind(shape.atomExprKinds, shape);
	}

	/**
	 * The operand shapes a CONSTANT expression may be built from: the operators the grammar declares
	 * pure, plus its grouping node. The literals, chains and identifiers a caller also admits are its
	 * own business — this is the operator half alone, which is what `prefer-inline` needs and what it
	 * used to spell as a 25-name table of its own.
	 */
	public static inline function pureOperandKinds(shape: RefShape): Array<String> {
		return withGroupingKind(shape.pureOperatorKinds, shape);
	}

	/**
	 * A node kind that contributes no side effect on its own — a `sideEffectFreeExprKinds` member
	 * of the grammar `shape` declares.
	 *
	 * The vocabulary used to be a hardcoded array widened by a NAME-CONVENTION stub
	 * (`kind.endsWith('Lit') || kind.endsWith('StringExpr')`), on the theory that a literal payload
	 * the list forgot is still a literal. It admitted two kinds the Haxe grammar declares no
	 * constant literal, and `Inline` — which DUPLICATES an initializer it is handed as
	 * side-effect-free — silently changed behaviour on both: `final r = ~/x(\d+)/;`
	 * read twice inlined to `(~/x(\d+)/).match(a) ? (~/x(\d+)/).matched(1) : ''`,
	 * two `EReg` values where the source had one, so the second never matched; `final o = {};`
	 * compared to itself inlined to `({}) == ({})`, true becoming false. Neither is reported, both
	 * compile. `LiteralClassificationTest` holds the vocabulary against the grammar's own literal
	 * declaration in BOTH directions, which is what the stub was standing in for.
	 */
	public static inline function isSafeKind(kind: String, shape: RefShape): Bool {
		return sideEffectFreeExprKinds(shape).contains(kind);
	}

	/**
	 * Whether `kind` is a segment of an interpolating literal whose bytes are TEXT rather than a
	 * reference — the plain-text fragment or one of the declared inert triggers (`$$` / a lone `$`).
	 */
	public static inline function isInertStringSegmentKind(kind: String, shape: RefShape): Bool {
		return kind == shape.stringInterpTextKind || (shape.stringInterpInertSegmentKinds ?? []).contains(kind);
	}

	/** Whether `node` declares a member: `isMemberDeclKind` over the node's own kind. */
	public static inline function isMemberDeclNode(node: QueryNode): Bool {
		return isMemberDeclKind(node.kind);
	}

	/**
	 * Every node kind an expression subtree may contain and still be SIDE-EFFECT-FREE, read off
	 * the grammar rather than enumerated here: the constant literals, every inert segment of a
	 * plain interpolating string (the text fragment and the inert `$$` / lone-`$` triggers), the
	 * identifier kind, the grouping kind, and the operators the grammar declares pure.
	 *
	 * A subtree of only these may be DROPPED (nothing observable is lost) or DUPLICATED (each
	 * copy computes the same value) — the gate behind `inline`, `inline-method` and the
	 * `unused-local` delete-fix. An INTERPOLATED string fails on its own children: a `${…}` hole
	 * or a `$name` shorthand projects a kind no vocabulary here admits.
	 *
	 * This layer used to spell the union as a 36-name array, and `InlineMethod` spelled a second
	 * copy of it. Both are gone: the two of them already disagreed with a THIRD spelling
	 * (`PreferInline.CONST_OP_KINDS`) over `Is` and `BitNot`, each of which one table called pure
	 * and the other did not.
	 */
	public static function sideEffectFreeExprKinds(shape: RefShape): Array<String> {
		final out: Array<String> = constantLiteralKinds(shape);
		inline function add(kind: Null<String>): Void if (kind != null && !out.contains(kind)) out.push(kind);
		add(shape.stringInterpTextKind);
		if (shape.stringInterpInertSegmentKinds != null) for (kind in shape.stringInterpInertSegmentKinds) add(kind);
		add(shape.identKind);
		add(shape.parenKind);
		if (shape.pureOperatorKinds != null) for (kind in shape.pureOperatorKinds) add(kind);
		return out;
	}

	/**
	 * Every expression root that needs NO parentheses when substituted into an operator context —
	 * the self-delimiting `atomicRootKinds` plus the grammar's `maximalPrecedenceRootKinds`, the
	 * roots that carry operand-bearing structure but outrank every operator.
	 *
	 * Over-wrapping is always safe and under-wrapping is a precedence bug, so a grammar that
	 * declares neither field falls back to parenthesising everything.
	 */
	public static function parenFreeRootKinds(shape: RefShape): Array<String> {
		final out: Array<String> = atomicRootKinds(shape);
		if (shape.maximalPrecedenceRootKinds != null) out.pushAllUnique(shape.maximalPrecedenceRootKinds);
		return out;
	}

	/**
	 * Every node kind the grammar declares an ALLOCATION-FREE COMPILE-TIME literal: its numeric,
	 * string, boolean and null vocabularies, unioned and deduped.
	 *
	 * Deliberately NOT derived from `literalTypeNames`, whose keys are "literal kind => the type it
	 * denotes" and would admit an ALLOCATING literal the moment a grammar names one (a regex kind
	 * mapped to its type is a legitimate entry there and is no constant). Each of the four fields
	 * unioned here is pinned by its own doc to a kind of value that carries no allocation, so the
	 * union grows correctly when a grammar gains a spelling.
	 */
	public static function constantLiteralKinds(shape: RefShape): Array<String> {
		final out: Array<String> = [];
		inline function add(kind: Null<String>): Void if (kind != null && !out.contains(kind)) out.push(kind);
		if (shape.numericLiteralKinds != null) for (kind in shape.numericLiteralKinds) add(kind);
		if (shape.stringLiteralKinds != null) for (kind in shape.stringLiteralKinds) add(kind);
		add(shape.boolLitKind);
		add(shape.nullLiteralKind);
		return out;
	}

	/**
	 * Whether `node` is an allocation-free compile-time literal — a `constantLiteralKinds` kind and,
	 * for the segmented spelling, one whose every segment is inert (`isInertStringSegmentKind`): an
	 * `${ … }` hole or a `$name` shorthand makes the literal a runtime concatenation instead.
	 *
	 * The one question `prefer-inline` (allocation-free operand) and `trivial-getter` (relocatable
	 * initializer) both ask, spelled once. Both used to spell the grammar's own ctor names, and both
	 * missed the same kinds: `HexLit` stood unlisted in `trivial-getter` until review found
	 * `_mask = 0xFF;` taking the `@:bypassAccessor` path a byte-equivalent `= 255;` did not.
	 */
	public static function isPlainLiteral(node: QueryNode, shape: RefShape): Bool {
		return constantLiteralKinds(shape).contains(node.kind) && (
			!(shape.interpolatingStringKinds ?? []).contains(node.kind)
			|| node.children.foreach(c -> isInertStringSegmentKind(c.kind, shape))
		);
	}

	/**
	 * Whether `node` is a compile-time literal safe to RELOCATE — to a field-initializer position
	 * (`trivial-getter`) or past the conditions of the chain it falls back from
	 * (`prefer-if-expression-assignment` / `prefer-ternary-assignment`, `DeclFallbackChain`): an
	 * allocation-free literal (`isPlainLiteral`), or one under a single negation. Evaluating it reads
	 * nothing and writes nothing, so WHEN it is evaluated can never change its value or anything else.
	 *
	 * The RHS travels as a VERBATIM span splice, so anything the grammar declares a constant literal
	 * is relocatable — which is why the kinds are read off the shape rather than spelled here. Both
	 * ways of spelling them by hand cost a correct rewrite: `HexLit` stood unlisted until review found
	 * `_mask = 0xFF;` taking the `@:bypassAccessor` path a byte-equivalent `= 255;` did not, and a
	 * `'$$'` / `'$'` segment read as non-text sent `_currency = '$';` the same way.
	 *
	 * The negation arm is one level and numeric-only, the shape `ConstantFieldScan.isScalarLiteral`
	 * already uses: `-1` projects as `negationKind(IntLit 1)`, so without it every negative default
	 * (`_mask = -1;`) took the bypass path while `255` folded clean. `- -1` is not admitted — one level
	 * is what the projection produces for a written negative literal, and a deeper chain is not a
	 * literal any grammar declares.
	 */
	public static function isMovableLiteral(node: QueryNode, shape: RefShape): Bool {
		final negation: Null<String> = shape.negationKind;
		return negation != null && node.kind == negation
			? node.children.length == 1 && (shape.numericLiteralKinds ?? []).contains(node.children[0].kind)
			: isPlainLiteral(node, shape);
	}

	/**
	 * Whether a member of a `declKind` type is static WITHOUT saying so — the grammar's
	 * `RefShape.implicitStaticFieldHostKinds` answer, narrowed to data members because an
	 * abstract's METHODS may be either and there the modifier still decides.
	 *
	 * Shared by the member operations, because a MODIFIER-only read routes an `enum abstract`
	 * value to the INSTANCE path — whose receiver resolution looks for a binding holding a
	 * VALUE of the type, and so never matches the type used as a namespace.
	 *
	 * OVER-REPORTS THE PROPERTY FORM, compiler-probed: `abstract A(Int) { public var
	 * length(get, never): Int; }` is legal and `length` is an INSTANCE member (`a.length`
	 * compiles; `A.length` errors `Cannot access non-static abstract field statically`), yet
	 * the query projection drops the accessor clause — it emits a bare `(VarMember length)`,
	 * indistinguishable from an `enum abstract` value. A caller that only picks a resolution
	 * path over-approximates harmlessly; a caller that WRITES must refuse the shape instead of
	 * trusting the answer (`MoveMember.resolveMovedMembers` does).
	 */
	public static function implicitlyStaticMember(declKind: String, memberKind: String, refShape: RefShape): Bool {
		final hosts: Null<Array<String>> = refShape.implicitStaticFieldHostKinds;
		return hosts != null && hosts.contains(declKind) && isDataFieldKind(memberKind);
	}

	/**
	 * Visit `node` and every descendant that can HOST a member declaration, so a caller can
	 * scan each host's direct children. Descends through wrappers — a `#if` region puts a
	 * member one level down, a typedef puts its fields under an `Anon` — but stops at the
	 * two places an anonymous structure is written as a TYPE rather than as a member list:
	 * inside a member (its annotation or its body) and in a declaration's own header (a
	 * type-parameter constraint, a heritage type argument, an abstract's underlying). An
	 * `{ var x:Int; }` there projects the very kinds a member does (`VarField` /
	 * `FinalField`), so descending reports its fields as members of the enclosing type —
	 * a phantom that has bitten the symbol index and `remove-member` alike.
	 *
	 * For a TYPE's members prefer `MemberBranchScan.eachTypeMember`, which additionally recovers
	 * the branch boundaries a flattened region loses, so each member sees the modifier run of its
	 * OWN branch. Either beats iterating a type node's `children` directly: that shortcut sees no
	 * member a `#if` region declares, and the miss is silent — the op reports success on a rewrite
	 * that omits the guarded declaration, or refuses a member that plainly exists.
	 */
	public static function eachMemberHost(node: QueryNode, visit: QueryNode -> Void): Void {
		visit(node);
		for (child in node.children) if (descendsToMemberHost(node.kind, child.kind)) eachMemberHost(child, visit);
	}

	/**
	 * Whether a `macro` modifier (kind `macroKind`) precedes the sibling at `index`
	 * within its modifier run. A member's modifiers project as separate childless,
	 * nameless sibling nodes immediately before it (`public static macro function f`
	 * → `(Public)(Static)(Macro)(FnMember f)`), so the run is scanned BACKWARD from
	 * `index`: a `macroKind` sibling means the member is macro-modified; a sibling for
	 * which `isResetBoundary` holds ends the run — the previous member or annotation,
	 * whose modifiers are not this one's. Pure modifier nodes (childless, nameless,
	 * non-boundary) are skipped over. `macroKind` null → always false.
	 *
	 * The reset boundary is the caller's, because it differs by intent: the call graph
	 * ends a run at ANY named or child-bearing node, the void-return check at a member
	 * declaration. Both agree for every valid Haxe modifier arrangement (the macro
	 * modifier always sits in a contiguous childless run right before its function), so
	 * the parameter preserves each caller's exact policy rather than unifying them.
	 */
	public static function macroModifierPrecedes(
		siblings: Array<QueryNode>, index: Int, macroKind: Null<String>, isResetBoundary: QueryNode -> Bool
	): Bool {
		if (macroKind == null) return false;
		var i: Int = index - 1;
		while (i >= 0) {
			final sib: QueryNode = siblings[i];
			if (sib.kind == macroKind) return true;
			if (isResetBoundary(sib)) return false;
			i--;
		}
		return false;
	}

	/**
	 * Is every node kind in `node`'s subtree side-effect-free per `sideEffectFreeExprKinds`?
	 * A strict WHITELIST: an unknown kind fails the walk, so the verdict is
	 * conservative — a missed-but-safe kind costs a spurious `false`, never an
	 * unsafe `true`. Calls, field / index access, object / array / map literals,
	 * lambdas, `new`, assignments, increment / decrement, and interpolated
	 * strings embedding any of these all fall outside the whitelist and yield
	 * `false`.
	 */
	public static function isSideEffectFree(node: QueryNode, shape: RefShape): Bool {
		// Derived ONCE per call and threaded through the walk: the vocabulary is a function of the
		// handed shape, so a per-node derivation would rebuild it for every node of the subtree.
		final kinds: Array<String> = sideEffectFreeExprKinds(shape);
		var safe: Bool = true;
		function walk(n: QueryNode): Void {
			if (!safe) return;
			if (!kinds.contains(n.kind)) {
				safe = false;
				return;
			}
			for (c in n.children) walk(c);
		}
		walk(node);
		return safe;
	}

	/**
	 * Whether spanned nodes `a` and `b` cover the same (trimmed) source text. Both
	 * must carry a span — a null span yields `false`, since the texts cannot be
	 * compared.
	 */
	public static function sameSource(a: QueryNode, b: QueryNode, source: String): Bool {
		final sa: Null<Span> = a.span;
		final sb: Null<Span> = b.span;
		return sa != null && sb != null && source.substring(sa.from, sa.to).trim() == source.substring(sb.from, sb.to).trim();
	}

	/** Whether the subtree rooted at `node` contains any node of kind `kind`. */
	public static function subtreeContainsKind(node: QueryNode, kind: String): Bool {
		return node.kind == kind || node.children.exists(c -> subtreeContainsKind(c, kind));
	}

	/** Whether the subtree rooted at `node` (the root included) holds a node carrying the name `name`, of any kind. */
	public static function subtreeContainsName(node: QueryNode, name: String): Bool {
		return node.name == name || node.children.exists(c -> subtreeContainsName(c, name));
	}

	/**
	 * Whether the subtree rooted at `node` (the root included) contains a node whose kind is
	 * in `kinds`; false for an empty `kinds`. The one answer to "does this subtree hold any of
	 * these kinds", opaque nodes not skipped — a walk that must not cross an opaque node asks
	 * `check.scan.LoopScan.containsKind`.
	 */
	public static function subtreeContainsAnyKind(node: QueryNode, kinds: Array<String>): Bool {
		return kinds.contains(node.kind) || node.children.exists(c -> subtreeContainsAnyKind(c, kinds));
	}

	/**
	 * Whether the subtree rooted at `node` contains — within the same scope — any node
	 * whose kind is in `kinds`, descending through children but STOPPING at (and not
	 * matching) a node whose kind is in `stopKinds`. The root `node` itself is not
	 * tested; only its descendants. The kind-set + stop-set generalization of
	 * `subtreeContainsKind`: the stop-set bounds the walk to one scope — e.g. a
	 * value-return / throw search that must not cross into a nested function or lambda.
	 */
	public static function subtreeContainsKindStopping(node: QueryNode, kinds: Array<String>, stopKinds: Array<String>): Bool {
		return node.children.exists(child ->
			!stopKinds.contains(child.kind) && (kinds.contains(child.kind) || subtreeContainsKindStopping(child, kinds, stopKinds))
		);
	}

	/**
	 * Index every node of one of `kinds` by its `from:to` span key — the lookup table
	 * a span-keyed-violation `fix` uses to recover the AST node behind a stored span.
	 * Shared by the `redundant-cast` / `redundant-null-coalescing` autofixes.
	 */
	public static function indexNodesByKind(node: QueryNode, kinds: Array<String>, out: Map<String, QueryNode>): Void {
		if (kinds.contains(node.kind)) {
			final span: Null<Span> = node.span;
			if (span != null) out['${span.from}:${span.to}'] = node;
		}
		for (c in node.children) indexNodesByKind(c, kinds, out);
	}

	/**
	 * Recursive kind / name / arity equality over two subtrees — the shared SHAPE-identity
	 * predicate. Spans and source formatting are ignored, so two nodes compare equal when
	 * they project the same tree regardless of where they sit or how they are laid out.
	 * `Matcher` uses it to enforce a reused metavariable (`$x` twice in one pattern must
	 * capture the same shape); `tail-merge` uses it as one half of its tail-identity test
	 * (paired with a whitespace-normalized source comparison, since shape equality alone
	 * cannot see a comment sitting INSIDE a statement's span).
	 */
	public static function structurallyEqual(a: QueryNode, b: QueryNode): Bool {
		if (a.kind != b.kind) return false;
		if (a.name != b.name) return false;
		// The type SLOT is not a child, so a walk over `children` alone reported
		// `(e : String)` and `(e : Bytes)` — and `final x:Int = 1` and `final x:String = 1` —
		// as the SAME shape: the annotation is the only thing telling them apart. Both null
		// is equal (an unannotated pair); one null is not. Inlined rather than given its own
		// helper: this type is already an `oversized-type`, and the test is two lines.
		final aType: Null<QueryNode> = a.type;
		final bType: Null<QueryNode> = b.type;
		if (aType == null || bType == null) {
			if (aType != bType) return false;
		} else if (!structurallyEqual(aType, bType)) {
			return false;
		}
		if (a.children.length != b.children.length) return false;
		for (k in 0...a.children.length) if (!structurallyEqual(a.children[k], b.children[k])) return false;
		return true;
	}

	/**
	 * The class-like container kinds — `visibilityContainerKinds` minus the
	 * abstract-without-instance-fields kinds (`AbstractDecl` / `EnumAbstractDecl`),
	 * whose members share one underlying `this` rather than declared instance fields.
	 * The scope in which a constructor-initialised field can be moved to its declaration.
	 */
	public static function classLikeContainerKinds(shape: RefShape): Array<String> {
		final all: Array<String> = shape.visibilityContainerKinds ?? [];
		return [ for (k in all) if (k != 'AbstractDecl' && k != 'EnumAbstractDecl') k ];
	}

	/**
	 * Span starts of the member declarations of `container` that carry a `static` modifier.
	 *
	 * Member-position `#if` regions are descended into: a guarded `static var` read as an instance
	 * field is the unsafe direction (its constructor assignment does not mean what a declaration
	 * initializer means). Branches are read as ONE flat run, and a `static` reaching a region from
	 * before it, or carried out of one, marks the members on both sides — over-marking is the safe
	 * direction here, since a member the reading calls static is one no caller will move.
	 */
	public static function staticMemberFroms(container: QueryNode, shape: RefShape): Array<Int> {
		final staticKind: Null<String> = shape.staticModifierKind;
		final members: Array<String> = shape.memberDeclKinds ?? [];
		final out: Array<Int> = [];
		if (staticKind == null) return out;
		collectStaticFroms(container, staticKind, members, false, out);
		return out;
	}

	/**
	 * The member host whose DIRECT children hold `member` — `container` itself, or the
	 * member-position conditional region one level down that actually declares it.
	 *
	 * Every sibling-run walk needs the real parent. Handed the container for a guarded member,
	 * `declGroupSpan` finds no sibling index and degrades to the bare node span, so a deletion built
	 * from it leaves the member's `private` / `@:meta` run behind — dangling text that does not parse.
	 * Falls back to `container` when `member` is not found under it at all, which keeps every
	 * pre-existing caller's behaviour byte for byte.
	 */
	public static function memberHostOf(container: QueryNode, member: QueryNode): QueryNode {
		var found: QueryNode = container;
		eachMemberHost(container, host -> if (host.children.contains(member)) found = host);
		return found;
	}

	/**
	 * The contiguous run of `modifierKinds` siblings right before `node` in `parent`, nearest first — empty when
	 * `node` is not a child of `parent` or nothing of those kinds precedes it.
	 */
	public static function precedingModifiers(node: QueryNode, parent: QueryNode, modifierKinds: Array<String>): Array<QueryNode> {
		final siblings: Array<QueryNode> = parent.children;
		final out: Array<QueryNode> = [];
		var i: Int = siblings.indexOf(node) - 1;
		while (i >= 0 && modifierKinds.contains(siblings[i].kind)) {
			out.push(siblings[i]);
			i--;
		}
		return out;
	}

	/**
	 * The modifier and metadata nodes (`modifierKinds`) directly before the node of `tree` spanning exactly `span` — a
	 * declaration, found by descending to it — nearest first; null when no node of `tree` spans `span`.
	 */
	public static function precedingAt(tree: QueryNode, span: Span, modifierKinds: Array<String>): Null<Array<QueryNode>> {
		var node: QueryNode = tree;
		while (true) {
			final child: Null<QueryNode> = node.children.find(c -> c.span != null && c.span.from <= span.from && c.span.to >= span.to);
			if (child == null) return null;
			if (child.span?.from == span.from && child.span?.to == span.to) return precedingModifiers(child, node, modifierKinds);
			node = child;
		}
	}

	/** `callKind` + `newExprKind` — the invocation kinds whose last child is the trailing argument; whichever the grammar names. */
	public static function invocationKinds(shape: RefShape): Array<String> {
		final kinds: Array<String> = [];
		final callKind: Null<String> = shape.callKind;
		if (callKind != null) kinds.push(callKind);
		final newExprKind: Null<String> = shape.newExprKind;
		if (newExprKind != null) kinds.push(newExprKind);
		return kinds;
	}

	/**
	 * `base` with each kind of `optional` the grammar sets appended — how a seam bundle folds the
	 * optional `RefShape` kinds of one family into a list.
	 */
	public static function withSetKinds(base: Array<String>, optional: Array<Null<String>>): Array<String> {
		final out: Array<String> = base.copy();
		for (k in optional) if (k != null) out.push(k);
		return out;
	}

	/**
	 * Whether code outside the project may name `member` of `container`: by the visibility modifier the member carries, and
	 * without one by what the type declaration gives an unmarked member (`publishesUnmarked`). Fails closed — a grammar with no
	 * public modifier kind, or a member whose parent cannot be found in `tree`, reads as exposed.
	 */
	public static function fieldExposed(
		tree: QueryNode, member: QueryNode, container: QueryNode, plugin: GrammarPlugin, shape: RefShape
	): Bool {
		final host: Null<QueryNode> = TreePath.parentOf(tree, member);
		if (shape.publicModifierKind == null || host == null) return true;
		final visibility: Array<String> = shape.visibilityModifierKinds ?? [];
		final runKinds: Array<String> = CheckScan.modifierKinds(shape).concat(plugin.metaShape().metaKinds);
		final written: Array<QueryNode> = precedingModifiers(member, host, runKinds).filter(m -> visibility.contains(m.kind));
		return written.length == 0
			? publishesUnmarked(tree, container, plugin, shape)
			: written.exists(m -> m.kind == shape.publicModifierKind);
	}

	/**
	 * Whether the type declaration `container` (a `final` wrapper included) makes a member without a visibility modifier
	 * public: it is declared under a public-by-default annotation or modifier (`publicDefaultMetaNames`, `extern`). An
	 * annotation a supertype carries is not read. Fails closed — a container whose parent cannot be found in `tree` publishes.
	 */
	public static function publishesUnmarked(tree: QueryNode, container: QueryNode, plugin: GrammarPlugin, shape: RefShape): Bool {
		// A type declared through a wrapper (`final class`) carries its modifiers on the wrapper.
		final wrapper: Null<QueryNode> = TreePath.parentOf(tree, container);
		final declared: QueryNode = wrapper != null && RefactorSupport.typeDeclOf(wrapper)?.nameNode == container ? wrapper : container;
		final outer: Null<QueryNode> = declared == container ? wrapper : TreePath.parentOf(tree, declared);
		if (outer == null) return true;
		final runKinds: Array<String> = CheckScan.modifierKinds(shape).concat(plugin.metaShape().metaKinds);
		final publicMetaNames: Array<String> = shape.publicDefaultMetaNames ?? [];
		final externKind: Null<String> = shape.externModifierKind;
		return precedingModifiers(declared, outer, runKinds)
			.exists(m -> m.kind == externKind || (m.name != null && publicMetaNames.contains(m.name)));
	}

	/**
	 * Collect the `from` of every static member under `host` into `out`, returning the modifier-run
	 * state the host's children leave behind. Descends into every nested member host — a
	 * member-position `#if` region above all — carrying `incoming` in, because a `static` written
	 * before the `#if` modifies the first member of whichever branch compiles, and carrying the
	 * region's own leftover out, because a region ending on `static` modifies the member after
	 * `#end`. Branches are read as one flat run: the question is only WHICH members are static, and
	 * a member the flat reading calls static is one no caller will move.
	 */
	private static function collectStaticFroms(
		host: QueryNode, staticKind: String, members: Array<String>, incoming: Bool, out: Array<Int>
	): Bool {
		var pending: Bool = incoming;
		for (child in host.children) {
			if (child.kind == staticKind) {
				pending = true;
			} else if (members.contains(child.kind)) {
				if (pending) {
					final sp: Null<Span> = child.span;
					if (sp != null) out.push(sp.from);
				}
				pending = false;
			} else if (descendsToMemberHost(host.kind, child.kind)) {
				// OR, not assignment: a `#if A static #end` region leaves `static` pending for the
				// member after `#end` in the A build, and a region that consumed it leaves nothing —
				// but `incoming` still reaches that member in the build where A is false. Over-marking
				// is the safe direction for this function (a member the flat reading calls static is
				// one no caller will move); dropping `incoming` was the unsafe one.
				pending = collectStaticFroms(child, staticKind, members, pending, out) || pending;
			}
		}
		return pending;
	}

	/**
	 * `kinds` plus the grammar's grouping node, deduped. Every vocabulary answering "what may this
	 * expression be made of" needs that pair: a grouping node is transparent, so admitting the content
	 * without admitting the wrapper refuses `(a + b)` where it accepts `a + b`.
	 */
	private static function withGroupingKind(kinds: Null<Array<String>>, shape: RefShape): Array<String> {
		final out: Array<String> = (kinds ?? []).copy();
		final paren: Null<String> = shape.parenKind;
		if (paren != null && !out.contains(paren)) out.push(paren);
		return out;
	}

}
