package anyparse.grammar.haxe.glue;

#if macro
import anyparse.core.ShapeTree.ShapeNode;
import anyparse.grammar.haxe.expr.HxComprehension;
import anyparse.macro.AnnotationKeys;
import anyparse.macro.AstPredLowering;
import anyparse.macro.CondConditionReader;
import anyparse.macro.MacroNames.*;
import anyparse.macro.MetaInspect;
import anyparse.macro.ShapeBuilder;
import anyparse.macro.TriviaTypeSynth;
import anyparse.macro.WeightLowering;
import haxe.macro.Context;
import haxe.macro.Expr;

using Lambda;

/**
 * Haxe-grammar AST-predicate tables — the domain knowledge behind the
 * writer/parser shape gates, generated as TYPED per-mode functions on
 * the `AstPreds` / `AstPredsT` / `AstPredsS` marker classes (see
 * `HxPredBuild`). Replaces the runtime-introspection predicates of
 * `HxExprUtil` (`Type.enumConstructor` / `Reflect.field` over
 * `Dynamic`): each predicate keeps its knowledge here as ctor tables
 * and operand indices, and the `AstPredLowering` base turns them into
 * pattern matches of the correct per-mode constructor path and arity.
 */
final class HxAstPredLowering extends AstPredLowering {

	public static inline final HX_EXPR: String = 'anyparse.grammar.haxe.expr.HxExpr';
	public static inline final HX_STATEMENT: String = 'anyparse.grammar.haxe.stmt.HxStatement';
	public static inline final HX_SWITCH_CASE: String = 'anyparse.grammar.haxe.stmt.HxSwitchCase';

	private static final TYPE_FIELD: String = 'type';
	private static final HX_TOP_LEVEL_DECL: String = 'anyparse.grammar.haxe.decl.HxTopLevelDecl';
	private static final HX_DECL: String = 'anyparse.grammar.haxe.decl.HxDecl';
	private static final HX_OBJECT_FIELD: String = 'anyparse.grammar.haxe.expr.HxObjectField';
	private static final HX_MEMBER_DECL: String = 'anyparse.grammar.haxe.decl.HxMemberDecl';
	private static final HX_CLASS_MEMBER: String = 'anyparse.grammar.haxe.decl.HxClassMember';
	private static final HX_MEMBER_MODIFIER: String = 'anyparse.grammar.haxe.meta.HxMemberModifier';
	private static final HX_ABSTRACT_DECL: String = 'anyparse.grammar.haxe.decl.HxAbstractDecl';
	private static final MEMBER_BEYOND_VALUE: String = 'memberBeyondValue';
	private static final CONDITIONAL_CTOR: String = 'Conditional';
	private static final HX_CONDITIONAL_MEMBER: String = 'anyparse.grammar.haxe.cond.HxConditionalMember';
	private static final HX_ELSEIF_MEMBER: String = 'anyparse.grammar.haxe.cond.HxElseifMember';

	/** The `HxClassMember` ctors that declare a method, whatever form its name or signature takes. */
	private static final FN_MEMBER_CTORS: Array<String> = ['FnMember', 'FinalModifiedMember', 'CondNameFnMember', 'CondSigFnMember'];

	/** The `HxClassMember` ctors that declare a field: a value unless it has accessors or is `static`. */
	private static final FIELD_MEMBER_CTORS: Array<String> = ['VarMember', 'FinalMember'];

	private static final HX_ENUM_MEMBER: String = 'anyparse.grammar.haxe.decl.HxEnumMember';
	private static final HX_FN_EXPR_BODY: String = 'anyparse.grammar.haxe.expr.HxFnExprBody';
	private static final HX_FN_BODY: String = 'anyparse.grammar.haxe.decl.HxFnBody';
	private static final HX_FN_BLOCK: String = 'anyparse.grammar.haxe.decl.HxFnBlock';

	/** `HxFnBlock`'s statement Star, the field its trivia slots are named after. */
	private static final FN_BLOCK_STMTS: String = 'stmts';

	private static final HX_TRY_CATCH_EXPR: String = 'anyparse.grammar.haxe.expr.HxTryCatchExpr';
	private static final HX_VAR_DECL: String = 'anyparse.grammar.haxe.decl.HxVarDecl';
	private static final HX_TYPEDEF_DECL: String = 'anyparse.grammar.haxe.decl.HxTypedefDecl';
	private static final HX_COND_DECL: String = 'anyparse.grammar.haxe.cond.HxConditionalDecl';

	/** The rule of `HxConditionalCommaList<HxExpr>`, under the instance name `ShapeBuilder` gives it. */
	private static final HX_COND_ARGS: String = ShapeBuilder.instancePath('anyparse.grammar.haxe.cond.HxConditionalCommaList', [HX_EXPR]);

	private static final HX_ELSEIF_DECL: String = 'anyparse.grammar.haxe.cond.HxElseifDecl';
	private static final HX_COND_SPLICE_TAIL_BODY: String = 'anyparse.grammar.haxe.cond.HxCondSpliceTailBody';
	private static final HX_ANON_MEMBER: String = 'anyparse.grammar.haxe.decl.HxAnonMember';
	private static final HX_ANON_FIELD: String = 'anyparse.grammar.haxe.decl.HxAnonField';
	private static final HX_ANON_VAR_BODY: String = 'anyparse.grammar.haxe.decl.HxAnonVarBody';
	private static final HX_TYPE: String = 'anyparse.grammar.haxe.types.HxType';
	private static final HX_METADATA: String = 'anyparse.grammar.haxe.meta.HxMetadata';
	private static final HX_META_CALL_ARGS: String = 'anyparse.grammar.haxe.meta.HxMetaCallArgs';
	private static final HX_INTERP_STRING: String = 'anyparse.grammar.haxe.lit.HxInterpString';
	private static final HX_STRING_SEGMENT: String = 'anyparse.grammar.haxe.lit.HxStringSegment';

	/** Generated helper of `metadataIsSimple` and `metadataIsShort`: an argument that spans lines whatever it weighs. */
	private static final META_ARG_SPANS_LINES: String = '_metaArgSpansLines';

	/** Generated predicate the anon-member separator gate calls on a field's declared type. */
	private static final TYPE_ENDS_WITH_BRACE: String = '_typeEndsWithBrace';

	/**
	 * The keyword a `HxExpr.CondSpliceTail` fragment starts with when it
	 * is an if-chain continuation rather than a standalone guarded
	 * statement. See `condSpliceTailElseLedField`.
	 */
	private static final ELSE_KEYWORD: String = 'else';

	/**
	 * `HxExpr` `*Assign` ctor names — every right-associative `=` infix
	 * (`Assign` plus the 14 compound forms). `stmtExprNoSemi` walks
	 * through an assignment-statement's right operand: the last token
	 * of `x = if (…) {…} else {…}` is the else block's `}`, so the
	 * trailing `;` is optional just like for the bare statement.
	 */
	private static final ASSIGN_CTORS: Array<String> = [
		'Assign',
		'AddAssign',
		'SubAssign',
		'MulAssign',
		'DivAssign',
		'ModAssign',
		'ShlAssign',
		'UShrAssign',
		'ShrAssign',
		'BitOrAssign',
		'BitAndAssign',
		'BitXorAssign',
		'NullCoalAssign',
		'BoolAndAssign',
		'BoolOrAssign'
	];

	/**
	 * `HxExpr` ctor names for every NON-assign binary infix operator
	 * whose right operand is an `HxExpr`. Same right-operand walk as
	 * `ASSIGN_CTORS`: Haxe's own rule is purely lexical —
	 * `Parser.semicolon` makes the `;` optional whenever the previously
	 * consumed token was `}`, regardless of which operator produced it.
	 * `Is` is deliberately absent (its right operand is an `HxType` and
	 * `a is T` carries its own statement-position entry in the
	 * brace/bracket-terminal set); `Ternary` is not binary — it has its
	 * own arm walking `elseExpr` (declared index 2, not 1).
	 */
	private static final BINOP_RHS_CTORS: Array<String> = [
		'Mul',
		'Div',
		'Mod',
		'Add',
		'Sub',
		'Shl',
		'UShr',
		'Shr',
		'BitOr',
		'BitAnd',
		'BitXor',
		'Eq',
		'NotEq',
		'LtEq',
		'GtEq',
		'Lt',
		'Gt',
		'Interval',
		'And',
		'Or',
		'NullCoal',
		'In',
		'ThinArrow',
		'Arrow'
	];

	/**
	 * `HxExpr` constructors that, at statement-expression position,
	 * leave the statement `}`/`]`/literal-terminated so no trailing `;`
	 * is needed: `{ … }` block, `{ k: v }` object literal, `[ … ]`
	 * array, `${expr}` interpolation block, `$b{exprs}` reification
	 * splice, and `a is T` (permissive last-stmt-in-block semantics
	 * pinned by `whitespace/issue_605_operator_is`). Recursion targets
	 * reached through the Assign / If / Meta / Return arms.
	 *
	 * `DollarReifExpr` is DELIBERATELY absent from `_binopRhsNoSemi`'s
	 * carve-out while present here: the carve-out keeps `;` strict for an
	 * assignment RHS that does not end with `}` (`x = [1, 2]`, `x = a is
	 * T`), and no fixture covers a reification splice as an assignment RHS
	 * (motivating source for the bare-statement entry: Pony
	 * `DIBuilder.hx` `$b{loadBody}` inside a `macro class` body). The
	 * asymmetry is intentional, not an oversight.
	 */
	private static final STMT_BRACE_TERMINAL_CTORS: Array<String> =
		['BlockExpr', 'ObjectLit', 'ArrayExpr', 'DollarBlockExpr', 'DollarReifExpr', 'Is'];

	/**
	 * `HxStatement` constructors whose prior occurrence in a BlockBody
	 * Star needs no `;` before the next statement: the brace-terminated
	 * family (closing `}` is the last token — including the two
	 * cond-splice open forms whose own `@:trail('}')` is the last
	 * token), the sep-terminated family (their `@:trail(';')` /
	 * `@:lit(';')` already consumed the separator), and the shapes the
	 * byte-check misses (`Conditional` ends `#end`, `EllipsisStmt` ends
	 * `.`, `CondSpliceBlockClose`).
	 */
	private static final NO_SEMI_STMT_CTORS: Array<String> = [
		'BlockStmt',
		'IfStmt',
		'WhileStmt',
		'ForStmt',
		'SwitchStmt',
		'SwitchStmtBare',
		'TryCatchStmt',
		'LocalFnStmt',
		'LocalInlineFnStmt',
		'UntypedBlockStmt',
		'CondSpliceBlockOpen',
		// A self-terminating `#if … ; #end` region closes the `return` at its own
		// `#end`, so the next statement needs no `;` between them — without this the
		// BlockBody Star refused to continue and the whole file skip-parsed in PLAIN
		// mode while the trivia parser accepted it (`CondSpliceReturnStmt`).
		'CondSpliceReturnStmt',
		// every branch of the region ends the assignment with its own `;`
		'CondSemiAssignStmt',
		'MetaCondStmt',
		'CondSpliceSwitchOpen',
		'VoidReturnStmt',
		'ThrowStmt',
		'DoWhileStmt',
		'ErrorStmt',
		'EmptyStmt',
		'TryCatchStmtBare',
		'Conditional',
		'EllipsisStmt',
		'CondSpliceBlockClose',
		// A block-tail region closes its own block at its own `#end`, so the next
		// statement needs no `;` between them — same self-terminating shape as
		// `CondSpliceBlockClose`, and without it PLAIN mode skip-parses the file
		// while the trivia parser accepts it (`CondSpliceBlockTail`).
		'CondSpliceBlockTail'
	];

	/**
	 * `var` / `final` (and static variants) statement constructors whose
	 * brace-termination depends on the init expression — all four wrap
	 * the same `HxVarDecl`, so one or-pattern case walks `.init`.
	 */
	private static final VAR_INIT_STMT_CTORS: Array<String> = ['VarStmt', 'FinalStmt', 'StaticVarStmt', 'StaticFinalStmt'];

	/**
	 * Import / using family ctors of `HxDecl` whose leaf carries a
	 * plain path String as its single positional arg — recognised by
	 * the between-imports leaf classifiers.
	 */
	private static final IMPORT_PATH_CTORS: Array<String> = ['ImportDecl', 'ImportWildDecl', 'UsingDecl', 'UsingWildDecl'];

	/**
	 * Import alias ctors of `HxDecl` — the path lives in the wrapped
	 * struct's `path` field instead of being a positional sibling (the
	 * lowering rejects multi-arg enum branches).
	 */
	private static final IMPORT_ALIAS_CTORS: Array<String> = ['ImportAliasDecl', 'ImportAliasInDecl'];

	/**
	 * `HxDecl` ctors after whose `#end` the fork keeps / re-adds a
	 * blank line before the following decl — the union of fork's
	 * `markImports` (import / using family) and `betweenTypes`
	 * (type-level decls) passes. Consumed by
	 * `tailLeafKeepsBlankAfterConditional`.
	 */
	private static final KEEPS_BLANK_CTORS: Array<String> = [
		'ImportDecl',
		'ImportWildDecl',
		'UsingDecl',
		'UsingWildDecl',
		'ImportAliasDecl',
		'ImportAliasInDecl',
		'ClassDecl',
		'InterfaceDecl',
		'AbstractClassDecl',
		'AbstractDecl',
		'EnumDecl',
		'EnumAbstractDecl',
		'TypedefDecl',
		'FnDecl',
		'VarDecl',
		'FinalDecl'
	];

	/**
	 * All generated predicate fields for this lowering's mode — this file's
	 * own, followed by the switch-case family `HxCasePredLowering` owns. The
	 * split is by size, not by contract: both lowerings run in the same mode
	 * over the same shape and their fields land in one marker class.
	 */
	public function generate(): Array<Field> {
		return [
			arrayBracketKindField(),
			endsWithCloseBraceField(),
			varDeclTailField(
				'varDeclTailEndsWithCloseBrace', 'endsWithCloseBrace',
				'True iff the LAST binding of a (possibly multi-variable) declaration ends with `}`.'
			),
			varInitDropsSemicolonField(),
			typedefBodyEndsWithBraceField(),
			varDeclTailField(
				'varDeclTailDropsSemicolon', 'varInitDropsSemicolon',
				'True iff the plain writer omits the `;` after the LAST binding of a (possibly multi-variable) declaration.'
			),
			operandIsBlockExprField(),
			tailStmtReadsExprPositionField(),
			elementIsConditionalEnumField(HX_STATEMENT, 's'),
			elementIsConditionalEnumField(HX_SWITCH_CASE, 'c'),
			elementIsConditionalEnumField(HX_OBJECT_FIELD, 'f'),
			elementIsConditionalDeclField(),
			elementIsConditionalFalseField(
				HX_EXPR, 'e',
				'Byte-parity: `HxExpr`\'s conditional shapes use the ctor names `ConditionalExpr` / `ConditionalArgs` / `CondSpliceExpr` '
				+ '/ `CondSpliceTail`, never `Conditional` — so the retired ctor-NAME check was constantly false for expression elements, '
				+ 'and a nested `#if` inside a `#if` args region never received the `alignedNestedIncrease` lift. Keep the false verdict; '
				+ 'widening to the real ctor set is a behavior change to make deliberately, against fork fixtures.'
			),
			elementIsConditionalFalseField(
				HX_MEMBER_DECL, 'm',
				'Byte-parity: the retired Dynamic adapter probed the struct\'s `.decl` field, which `HxMemberDecl` does not have ('
				+ 'its wrapper field is `.member`), so a nested conditional MEMBER never lifted. Keep the false verdict; widening to '
				+ '`.member` → `HxClassMember.Conditional` is a behavior change to make deliberately, against fork fixtures.'
			),
			elementIsConditionalFalseField(
				HX_ENUM_MEMBER, 'c', 'A nested conditional constructor does not lift, the same layout as a nested conditional member.'
			),
			stmtExprNoSemiField(),
			stmtExprNoSemiAtField(),
			binopRhsNoSemiField(),
			condSpliceTailElseLedField(),
			stmtNoSemiField(),
			anonMemberNoSepField(),
			anonVarBodyEndsWithBraceField(),

			typeEndsWithBraceField(),
			condLeafWalkerField('betweenImportsTailLeafClassify', true, '_classifyImportLeafTail'),
			condLeafWalkerField('betweenImportsHeadLeafClassify', false, '_classifyImportLeafHead'),
			condLeafWalkerField('tailLeafKeepsBlankAfterConditional', true, '_classifyKeepsBlankLeaf'),
			importLeafClassifierField('_classifyImportLeafTail', 'betweenImportsTailLeafClassify'),
			importLeafClassifierField('_classifyImportLeafHead', 'betweenImportsHeadLeafClassify'),
			keepsBlankLeafClassifierField(),
			complexItemKindsField(),
			containerItemKindsField(),
			// Which element of a delimited list is an array comprehension, for `WrapList`'s `comprehensionItems` axis.
			predField(
				'comprehensionItems', [{ name: 'items', type: macro : Array<Any> }],
				macro : Array<Bool>, macro anyparse.grammar.haxe.glue.HxComplexItems.comprehensionItems(items),
				'Which element of a delimited list is an array comprehension, for `WrapList`\'s `comprehensionItems` axis.'
			),
			typeParamItemCountField(),
			predField(
				'longFormItemCount', [{ name: 'anonItems', type: macro : Array<Any> }],
				macro : Int, macro anyparse.grammar.haxe.glue.HxLongFormItems.count(anonItems),
				'How many elements of a delimited list are declared in the long form, for `WrapList`\'s `longFormItemCount` axis.'
			),
			predField(
				'itemWeights', [{ name: 'weighed', type: macro : Array<Any> }],
				macro : Array<Int>,
				macro anyparse.grammar.haxe.glue.HxComplexItems.weights(
					weighed, n -> exprLayoutWeight(cast n), m -> anonMemberLayoutWeight(cast m)
				),
				'The layout weight of each element of a delimited list, for `WrapList`\'s `itemWeights` axis.'
			),
			moduleOnlyTypedefsField(),
			ternaryBranchHoldsMultilineBlockField(),
			predField(
				'ternaryBranchEndsInTailBlock', [valueArg('e', HX_EXPR)],
				macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.endsInTailBlock(e),
				'True iff a ternary operand ends in a non-empty block or collection with no block ahead of it.'
			),
			predField(
				'ternaryBranchIsSimple', [valueArg('e', HX_EXPR)],
				macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isSimpleBranch(e),
				'True iff a ternary operand is a literal, an identifier or a one-step field of an identifier.'
			),
			predField(
				'ternaryBranchIsBlock', [valueArg('e', HX_EXPR)],
				macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isBlockBranch(e),
				'True iff a ternary operand is a non-empty block or object literal.'
			),
			predField(
				'exprIsAtom', [valueArg('e', HX_EXPR)],
				macro : Bool, macro exprLayoutWeight(e) == anyparse.grammar.haxe.glue.HxLayoutWeight.ATOM,
				'True iff an expression weighs as an atom: a name, a literal or a field or index chain of them, negated or in parens.'
			),
			predField(
				'ternaryHeadIsPlain',
				[valueArg('c', HX_EXPR), valueArg('a', HX_EXPR), valueArg('b', HX_EXPR)],
				macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b, n -> exprLayoutWeight(cast n)),
				'True iff a ternary `c ? a : b` has a call or `new` b, a plain a and a plain c or one comparison of plain operands.'
			),
			ternaryBranchIsNestedTernaryField(),
			fnBodyEmptyField('fnBodyEmpty', HX_FN_BODY, ['NoBody']),
			fnBodyEmptyField('fnExprBodyEmpty', HX_FN_EXPR_BODY, []),
			memberBeyondValueField(),
			abstractBodyBeyondValuesField(),
			metadataIsSimpleField(
				'metadataIsSimple', HxLayoutWeight.CALL,
				'True iff a metadata takes no argument, or one that weighs at most as a call and does not span lines.'
			),
			metadataIsSimpleField(
				'metadataIsShort', HxLayoutWeight.EXPRESSION,
				'True iff a metadata takes no argument, or one that weighs at most as an expression, so no call, and does not span lines.'
			),
			metaArgSpansLinesField(),
			predField(
				'metadataWeight', [valueArg('m', HX_METADATA)],
				macro : Int, macro metadataLayoutWeight(m),
				'The layout weight of a metadata, which a `Fit` run sums over the parts of one joined line.'
			),
			predField(
				'memberTailWeight', [valueArg('d', HX_MEMBER_DECL)],
				macro : Int, macro memberTailLayoutWeight(d),
				'The layout weight a member declaration carries after its signature: its expression body\'s.'
			),
			predField(
				'topLevelTailWeight', [valueArg('d', HX_TOP_LEVEL_DECL)],
				macro : Int, macro topLevelTailLayoutWeight(d),
				'The layout weight a module-level declaration carries after its signature: its expression body\'s.'
			),
			modifiersLeadWithComplexRegionField(),
			modifiersLeadWithRegionField(
				'modifiersLeadWithRegion', macro true, 'True iff a member\'s modifiers open with a conditional region.'
			)
		].concat(new HxCasePredLowering(_shape, _mode).generate()).concat(new WeightLowering(_shape, _mode).generate(
			[
				{ rule: HX_EXPR, name: 'exprLayoutWeight' },
				{ rule: HX_EXPR, name: 'exprAdditiveWeight', sums: [HX_EXPR] },
				{ rule: HX_METADATA, name: 'metadataLayoutWeight' },
				{ rule: HX_ANON_MEMBER, name: 'anonMemberLayoutWeight', sums: [HX_TYPE, HX_ANON_FIELD] }
			],
			[
				{ rule: HX_MEMBER_DECL, name: 'memberTailLayoutWeight' },
				{ rule: HX_TOP_LEVEL_DECL, name: 'topLevelTailLayoutWeight' }
			]
		));
	}

	/**
	 * `endsWithCloseBrace(e) → Bool` — true iff `e` is a control-flow
	 * expression whose `}` may serve as a statement terminator on the
	 * rhs of `var x = …` / `final x = …`. The `optionalSemicolon` "never" policy on
	 * `HxClassMember.VarMember` / `FinalMember` and the `HxStatement` var family asks it through
	 * `varDeclTailEndsWithCloseBrace`, of the LAST binding (drop the `;` iff true); the plain
	 * writer's gate asks the narrower `varInitDropsSemicolon`.
	 *
	 * True (brace-terminated): `SwitchExpr` / `SwitchExprBare` /
	 * `BlockExpr` / `ObjectLit` / `MacroClassExpr` outright; `FnExpr` /
	 * `NamedFnExpr` with a `BlockBody`; and recursion through the value-position
	 * wrappers — `MacroExpr` / `MetaExpr` operands, `Ternary`'s else
	 * branch, `for` / `while` bodies, `IfExpr`'s last evaluated branch
	 * (`elseBranch` when present, else `thenBranch`), `TryExpr`'s last
	 * catch body (or the try body with no catches). Everything else —
	 * bare literals, calls, non-wrapped binops — is false. The corpus
	 * behaviour is pinned by the fork fixtures
	 * (`issue_119_expression_case`, `inline_calls`,
	 * `issue_254_case_colon*`); `stmtExprNoSemi` reuses the predicate
	 * read-only for its non-recursive tail cases.
	 */
	private function endsWithCloseBraceField(): Field {
		inline function rec(e: Expr): Expr return { expr: ECall(ident('endsWithCloseBrace'), [e]), pos: Context.currentPos() };
		final recEl: Expr = rec(macro _el);
		final recThen: Expr = rec(field(ident('_s'), 'thenBranch'));
		final recTryBody: Expr = rec(field(ident('_t'), 'body'));
		final recLastCatch: Expr = rec(field(starElem(HX_TRY_CATCH_EXPR, 'catches', macro _cs[_cs.length - 1]), 'body'));
		final fnBodySwitch: Expr = nullSwitch(
			field(ident('_f'), 'body'), macro false, [caseOf(HX_FN_EXPR_BODY, ['BlockBody'], macro true)], macro false
		);
		final body: Expr = nullSwitch(ident('e'), macro false, [
			caseOf(HX_EXPR, ['SwitchExpr', 'SwitchExprBare', 'BlockExpr', 'ObjectLit', 'MacroClassExpr'], macro true),
			caseBind(HX_EXPR, 'MacroExpr', [0 => '_o'], rec(ident('_o'))),
			metaOperandCase(o -> rec(o)),
			caseBind(HX_EXPR, 'Ternary', [2 => '_e2'], rec(ident('_e2'))),
			caseBind(HX_EXPR, 'ForExpr', [0 => '_s'], rec(field(ident('_s'), 'body'))),
			caseBind(HX_EXPR, 'WhileExpr', [0 => '_s'], rec(field(ident('_s'), 'body'))),
			caseBind(
				HX_EXPR, 'IfExpr', [0 => '_s'], macro {
					final _el = _s.elseBranch;
					_el != null ? $recEl : $recThen;
				}
			),
			caseBind(HX_EXPR, 'FnExpr', [0 => '_f'], fnBodySwitch),
			// `function name() { … }` ends at its body's `}` exactly as the anonymous spelling
			// does (`x = function n() { return 1; } trace(x());` runs on Haxe 4.3.7).
			caseBind(HX_EXPR, 'NamedFnExpr', [0 => '_f'], fnBodySwitch),
			caseBind(
				HX_EXPR, 'TryExpr', [0 => '_t'], macro {
					final _cs = _t.catches;
					_cs.length == 0 ? $recTryBody : $recLastCatch;
				}
			)
		], macro false);
		return predField(
			'endsWithCloseBrace', [valueArg('e', HX_EXPR)],
			macro : Bool, body, 'True iff the expression\'s surface form ends with `}` for the var/final-rhs `;` gate (recursive).'
		);
	}

	/**
	 * `varDeclTailEndsWithCloseBrace(d) → Bool` — `endsWithCloseBrace`
	 * asked of the binding that actually OWNS the statement's trailing
	 * `;`, i.e. the LAST one in a multi-variable declaration. `HxVarDecl`
	 * is right-recursive through `more[0].decl` (see `HxVarMore`), so
	 * `var a = { … }, b = 2;` reaches the writer as a head whose `init`
	 * is brace-terminated while the token before the `;` is `2`.
	 *
	 * Drives `@:fmt(optionalSemicolon('varDeclTailEndsWithCloseBrace'))`
	 * on the `var` / `final` family. Reading the HEAD's `init` there instead
	 * drops the `;` off that statement and emits `var a = switch … }, b = 2`
	 * before a `}`, which is `Missing ;`.
	 *
	 * Built once per init predicate `initPred`: `varDeclTailDropsSemicolon` is the same walk asking
	 * `varInitDropsSemicolon`, the plain writer's `trailOptShapeGate`.
	 */
	private function varDeclTailField(name: String, initPred: String, doc: String): Field {
		final tailDecl: Expr = field(starElem(HX_VAR_DECL, 'more', macro _m[_m.length - 1]), 'decl');
		final recTail: Expr = { expr: ECall(ident(name), [tailDecl]), pos: Context.currentPos() };
		final headInit: Expr = { expr: ECall(ident(initPred), [field(ident('d'), 'init')]), pos: Context.currentPos() };
		final body: Expr = macro {
			if (d == null) return false;
			final _m = d.more;
			_m.length == 0 ? $headInit : $recTail;
		};
		return predField(name, [valueArg('d', HX_VAR_DECL)], macro : Bool, body, doc);
	}

	/**
	 * `varInitDropsSemicolon(e) → Bool` — whether the PLAIN writer omits the `;` after a var / final
	 * initializer. A `{ … }` value — an object literal or a block expression — keeps it, as the trivia
	 * writer keeps the `;` the source wrote; every other `}`-ended shape (`switch`, a block-bodied
	 * `function`, a `try … catch`) answers as `endsWithCloseBrace`, which stays the answer to whether the
	 * `;` may be omitted at all (`optionalSemicolon` "never").
	 */
	private function varInitDropsSemicolonField(): Field {
		final body: Expr = nullSwitch(
			ident('e'), macro false, [caseOf(HX_EXPR, ['BlockExpr', 'ObjectLit'], macro false)], macro endsWithCloseBrace(e)
		);
		return predField(
			'varInitDropsSemicolon', [valueArg('e', HX_EXPR)],
			macro : Bool, body, 'True iff the plain writer omits the `;` after this var / final initializer.'
		);
	}

	/**
	 * `operandIsBlockExpr(e) → Bool` — true iff a `macro <operand>`
	 * reification's operand is a block (`macro { … }`). Drives
	 * `@:fmt(clearExprPosition)` on `HxExpr.MacroExpr`: a macro-BLOCK's
	 * statements are reified code and yield nothing to the enclosing
	 * expression position, so the operand reverts to statement-position
	 * body policy (the block-tail SI-2 expression frame is dropped). A
	 * non-block operand (`macro if (1) 2 else 3`) is TRANSPARENT —
	 * `macro` does not change expression-vs-statement position — so the
	 * clear must NOT fire there.
	 */
	private function operandIsBlockExprField(): Field {
		final body: Expr = nullSwitch(ident('e'), macro false, [caseOf(HX_EXPR, ['BlockExpr'], macro true)], macro false);
		return predField(
			'operandIsBlockExpr', [valueArg('e', HX_EXPR)],
			macro : Bool, body, 'True iff a `macro <operand>` reification operand is a `{ … }` block.'
		);
	}

	/**
	 * `tailStmtReadsExprPosition(s) → Bool` — true iff a block-body /
	 * case-body TAIL statement is a NO-ELSE `if` whose body placement
	 * dispatches on `_inExprPosition` (`HxStatement.IfStmt`). Fork
	 * parity: an `if` whose direct parent is a block brace or a
	 * non-value-yielded switch-case colon is a STATEMENT — its body
	 * uses `sameLine.ifBody`, never `sameLine.expressionIf` — so a
	 * block/case tail `if` drops (or reduces) the inherited
	 * expression-position frame instead of force-propagating it. An
	 * `if` WITH an `else` keeps the frame so the chain breaks together
	 * as one ladder (`@:fmt(ifElseLadder)`, mirrors the `noSiblingFallback`
	 * no-else gate); `for` / `while` tails are excluded — the fork
	 * breaks their expression-position bodies, so force-propagation
	 * already matches. Consumed by the `@:fmt(clearExprPositionNonTail)`
	 * tail-barrier emissions.
	 */
	private function tailStmtReadsExprPositionField(): Field {
		final elseAccess: Expr = field(ident('_i'), 'elseBody');
		final body: Expr = nullSwitch(
			ident('s'), macro false,
			[caseBind(HX_STATEMENT, 'IfStmt', [0 => '_i'], macro $elseAccess == null)],
			macro false
		);
		return predField(
			'tailStmtReadsExprPosition', [valueArg('s', HX_STATEMENT)],
			macro : Bool, body, 'True iff a body-tail statement is a no-else `if` (drops the inherited expression-position frame).'
		);
	}

	/**
	 * `elementIsConditional_<ElemRule>(v) → Bool` family — true iff a
	 * cond-comp body / elseBody Star element (or a blockEnded statement
	 * Star element, for the sep-suppression probe) is itself a nested
	 * preprocessor `Conditional`. Drives the writer-side
	 * `alignedNestedIncrease` indent rule: the engine wraps a nested
	 * conditional element (markers AND guarded body) one indent level
	 * deeper than the surrounding region, accumulating per conditional
	 * depth — mirrors haxe-formatter's
	 * `Indenter.calcConsecutiveConditionalLevel`. The emission site
	 * derives the `elementIsConditional_<ElemRule>` name from the
	 * Star's element rule; one variant per element rule shape:
	 *
	 *  - enum elements with a `Conditional` ctor (`HxStatement` /
	 *    `HxSwitchCase` / `HxObjectField`) → this ctor probe;
	 *  - the `HxTopLevelDecl` struct → `.decl`-wrapped probe
	 *    (`elementIsConditionalDeclField`);
	 *  - shapes the probe can never match (`HxExpr` /
	 *    `HxMemberDecl`) → constant false
	 *    (`elementIsConditionalFalseField`).
	 */
	private function elementIsConditionalEnumField(rule: String, argName: String): Field {
		final body: Expr = nullSwitch(ident(argName), macro false, [caseOf(rule, ['Conditional'], macro true)], macro false);
		return predField(
			'elementIsConditional_${simpleName(rule)}', [valueArg(argName, rule)],
			macro : Bool, body, 'True iff a cond-comp body Star element is itself a nested `Conditional`.'
		);
	}

	/**
	 * Decl-Star member of the `elementIsConditional_*` family
	 * (`HxConditionalDecl.body` elements): the element is an
	 * `HxTopLevelDecl` STRUCT whose `.decl` field carries the
	 * `Conditional` ctor.
	 */
	private function elementIsConditionalDeclField(): Field {
		final declAccess: Expr = field(ident('d'), 'decl');
		final inner: Expr = sw(declAccess, [caseOf(HX_DECL, ['Conditional'], macro true)], macro false);
		final body: Expr = macro d == null ? false : $inner;
		return predField(
			'elementIsConditional_HxTopLevelDecl', [valueArg('d', HX_TOP_LEVEL_DECL)],
			macro : Bool, body, 'True iff a cond-comp body Star decl element wraps a nested `Conditional` in its `.decl`.'
		);
	}

	/** Constant-false member of the `elementIsConditional_*` family — see `doc` for why the shape can never match. */
	private function elementIsConditionalFalseField(rule: String, argName: String, doc: String): Field {
		return predField('elementIsConditional_${simpleName(rule)}', [valueArg(argName, rule)], macro : Bool, macro false, doc);
	}

	/**
	 * `stmtExprNoSemi(e) → Bool` — true iff `e`, standing as a
	 * statement (`HxStatement.ExprStmt`), is `}`-terminated so Haxe
	 * needs no trailing `;`. Drives the parser-side
	 * `@:fmt(trailOptParseGate('stmtExprNoSemi'))` gate on `ExprStmt`:
	 * gate true → `;` optional (consumed if present); false → `;`
	 * required (the parser throws to terminate the statement,
	 * preserving multi-statement boundary detection — the property a
	 * blanket `@:trailOpt` would destroy on the catch-all).
	 *
	 * Note (ω-slice-X3): this predicate is no longer the sole authority
	 * on `ExprStmt`'s trail-`;` elision — the parse-time gate is a
	 * 3-disjunct OR with `peekKw(ctx, "else")` and `peekLit(ctx, "}")`.
	 * The intrinsic arms here remain load-bearing for the recursive
	 * paths (Assign / Meta / Return / If recursing into an RHS or
	 * branch) where the lookahead is checked at the OUTER `ExprStmt`,
	 * not at the inner recursion.
	 */
	private function stmtExprNoSemiField(): Field {
		final body: Expr = { expr: ECall(ident('_stmtExprNoSemiAt'), [ident('e'), macro false]), pos: Context.currentPos() };
		return predField(
			'stmtExprNoSemi', [valueArg('e', HX_EXPR)],
			macro : Bool, body, 'True iff the expression at the top of an `ExprStmt` needs no trailing `;` (see `_stmtExprNoSemiAt`).'
		);
	}

	/**
	 * `stmtExprNoSemi`'s worker, carrying the one bit the public entry
	 * cannot: whether `e` sits at the TOP of an `ExprStmt` (`nested`
	 * false) or was reached by walking into an operand of it (`nested`
	 * true).
	 *
	 * The bit exists for the ctors whose grammar node owns an inner
	 * `@:trailOpt(';')` — `IfExpr` (`HxIfExpr.thenBranch`) and `ForExpr`
	 * (`HxForExpr.body`). Those slots consume the statement's `;`
	 * before the `ExprStmt` gate ever runs, so a NESTED occurrence must
	 * not `expectLit` a second one (`a << if (e) f(m); x();` failed at
	 * `x` while `a << if (e) f(m);; x();` parsed — that pair exposed
	 * the swallow). `FnExpr`'s `ExprBody` arm carries the same
	 * `nested ||` relaxation for BYTE-PARITY with the retired worker,
	 * although `HxFnExprBody.ExprBody` owns NO trail slot (that slot
	 * lives on the member-level `HxFnBody.ExprBody`; the retired doc
	 * cited the wrong enum) — its motivating source
	 * (`t.onClick << function () if (enabled) …`) reaches `true`
	 * through the `IfExpr` arm regardless. At the TOP of an `ExprStmt`
	 * the same relaxation is
	 * WRONG: a statement that starts with `if` / `for` / `function`
	 * dispatches to its statement production first and only
	 * fail-rewinds into the `ExprStmt` catch-all when that production
	 * could NOT parse it — precisely because the body's `;` is missing
	 * — so the top-level walk keeps the strict answer
	 * (`HxControlFlowSliceTest.testElsePeekScopedToElseOnly` pins the
	 * regression). Transparent wrappers (`MacroExpr` / `MetaExpr`)
	 * propagate `nested` unchanged; every genuine operand descent
	 * (binop RHS, ternary else, return value, lambda body) passes
	 * `true`. `WhileExpr` deliberately has NO arm — `HxWhileExpr.body`
	 * owns no trail slot, so its `;` survives to the enclosing gate and
	 * the body walk in `endsWithCloseBrace` (default arm) stays the
	 * right answer.
	 */
	private function stmtExprNoSemiAtField(): Field {
		inline function at(e: Expr, nested: Expr): Expr
			return { expr: ECall(ident('_stmtExprNoSemiAt'), [e, nested]), pos: Context.currentPos() };
		final fnBodySwitch: Expr = nullSwitch(field(ident('_f'), 'body'), macro false, [
			caseOf(HX_FN_EXPR_BODY, ['BlockBody'], macro true),
			caseBind(HX_FN_EXPR_BODY, 'ExprBody', [0 => '_e'], macro nested || ${at(ident('_e'), macro true)})
		], macro false);
		// A NAMED function expression has no byte-parity history to keep: its `HxFnExprBody` owns
		// no trail slot, so an expression body's answer is the body's own at every depth
		// (`x = function n() return 1 trace(x());` is `Missing ;`).
		final namedFnBodySwitch: Expr = nullSwitch(field(ident('_f'), 'body'), macro false, [
			caseOf(HX_FN_EXPR_BODY, ['BlockBody'], macro true),
			caseBind(HX_FN_EXPR_BODY, 'ExprBody', [0 => '_e'], at(ident('_e'), macro true))
		], macro false);
		final ifArm: Expr = {
			final recElse: Expr = at(ident('_el'), macro true);
			final recThen: Expr = at(field(ident('_s'), 'thenBranch'), macro true);
			macro {
				final _el = _s.elseBranch;
				_el != null ? $recElse : nested ? true : $recThen;
			};
		}
		final body: Expr = nullSwitch(ident('e'), macro false, [
			// Any binary infix at statement position — the right operand
			// owns the statement's last token in both families.
			caseBindMulti(HX_EXPR, ASSIGN_CTORS.concat(BINOP_RHS_CTORS), [1 => '_r'], macro _binopRhsNoSemi(_r)),
			// `macro class … { members }` always ends with the members `}`.
			caseOf(HX_EXPR, ['MacroClassExpr'], macro true),
			// `macro <operand>` — `}`-terminated iff the operand is a
			// BlockExpr or itself statement-brace-terminated (transparent
			// wrapper: `nested` propagates).
			caseBind(HX_EXPR, 'MacroExpr', [0 => '_o'], macro operandIsBlockExpr(_o) || ${at(ident('_o'), ident('nested'))}),
			// `@:meta expr` — the statement's last token is the inner
			// expr's last token (transparent wrapper).
			metaOperandCase(o -> at(o, ident('nested'))),
			// `return expr` — reaches ExprStmt only via MetaExpr.
			caseBind(HX_EXPR, 'ReturnExpr', [0 => '_v'], at(ident('_v'), macro true)),
			// `if (c) then else else'` — see the worker doc for the
			// nested-vs-top asymmetry.
			caseBind(HX_EXPR, 'IfExpr', [0 => '_s'], ifArm),
			// `c ? a : b` — the else branch owns the statement's last
			// token; re-entering HERE (not endsWithCloseBrace) keeps the
			// binop / lambda tails visible below the ternary.
			caseBind(HX_EXPR, 'Ternary', [2 => '_e2'], at(ident('_e2'), macro true)),
			// `function (…) body` — HxFnExprBody dispatch incl. the
			// ExprBody `@:trailOpt(';')` swallow.
			caseBind(HX_EXPR, 'FnExpr', [0 => '_f'], fnBodySwitch),
			caseBind(HX_EXPR, 'NamedFnExpr', [0 => '_f'], namedFnBodySwitch),
			// `for (…) body` — HxForExpr.body carries `@:trailOpt(';')`,
			// same swallow as HxIfExpr.thenBranch.
			caseBind(HX_EXPR, 'ForExpr', [0 => '_s'], macro nested || ${at(field(ident('_s'), 'body'), macro true)}),
			// `(…) -> body` / `(…) => body` — the lambda structs own no
			// terminator slot, so the answer is the body's. Two cases:
			// or-pattern captures must agree in type and the two lambda
			// structs differ.
			caseBind(HX_EXPR, 'ThinParenLambdaExpr', [0 => '_l'], at(field(ident('_l'), 'body'), macro true)),
			caseBind(HX_EXPR, 'ParenLambdaExpr', [0 => '_l'], at(field(ident('_l'), 'body'), macro true)),
			// `untyped <expr>` — transparent keyword wrapper with no
			// terminator slot; whatever swallowed the `;` sits inside the
			// operand, so ask as NESTED.
			caseBind(HX_EXPR, 'UntypedExpr', [0 => '_o'], at(ident('_o'), macro true)),
			// `<operand> #if … #end` — only an `else`-led fragment elides
			// the terminator (see `_condSpliceTailElseLed`), and only a RAW
			// body can be one: an `else` keyword is neither an infix
			// operator nor a comma, so the structured branches never claim
			// such a fragment.
			caseBind(HX_EXPR, 'CondSpliceTail', [1 => '_body'], sw(ident('_body'), [
				caseBind(HX_COND_SPLICE_TAIL_BODY, 'RawTail', [0 => '_raw'], macro _condSpliceTailElseLed(_raw))
			], macro false)),
			// Recursion targets (reached through Assign / IfExpr / … —
			// standalone `{…}` at statement position is BlockStmt).
			caseOf(HX_EXPR, STMT_BRACE_TERMINAL_CTORS, macro true)
		], macro endsWithCloseBrace(e));
		return predField(
			'_stmtExprNoSemiAt',
			[valueArg('e', HX_EXPR), { name: 'nested', type: macro : Bool }],
			macro : Bool, body,
			'Worker for `stmtExprNoSemi` — `nested` marks an operand descent (inner `@:trailOpt` already claimed the `;`).'
		);
	}

	/**
	 * Any binary infix's right operand at statement position. Carve-out:
	 * `x = [1, 2]` / `x = a is Int` keep `;` strict — neither ends with
	 * `}`, which is the one token Haxe lets stand in for the terminator.
	 * An object literal or a `${expr}` DOES end with `}`, so `x = {a: 1}`
	 * needs no `;`, exactly as the compiler accepts it. The carve-out
	 * lives here, not in the brace-terminal set, so the Meta / Return / If
	 * arms still see them as brace-terminated; it applies to the
	 * non-assign family too, so the two stay indistinguishable.
	 */
	private function binopRhsNoSemiField(): Field {
		final recurse: Expr = { expr: ECall(ident('_stmtExprNoSemiAt'), [ident('r'), macro true]), pos: Context.currentPos() };
		final body: Expr = nullSwitch(ident('r'), macro false, [caseOf(HX_EXPR, ['ArrayExpr', 'Is'], macro false)], recurse);
		return predField(
			'_binopRhsNoSemi', [valueArg('r', HX_EXPR)],
			macro : Bool, body, 'Right-operand walk for the binop arms of `_stmtExprNoSemiAt`, with the assign-RHS literal carve-out.'
		);
	}

	/**
	 * True iff a `HxExpr.CondSpliceTail` fragment is an if-chain
	 * CONTINUATION — its raw text, past the condition atom, starts with
	 * the `else` keyword. Such a region cannot begin a statement on its
	 * own: the governing `if` head's `@:trailOpt(';')` already
	 * swallowed the statement's `;` BEFORE the region opened, so
	 * demanding a second `;` after the `#end` terminates the enclosing
	 * block Star one statement early (openfl
	 * `TextEngine.hx:1183`). Every OTHER fragment shape is an
	 * independent guarded statement and the mandatory `;` is what makes
	 * the Trivia-mode parser reject the postfix reading and re-read the
	 * region as a statement-scope `Conditional` (client
	 * `GpuInlinePipeline.hx:48` — a blanket true glued the two into one
	 * postfix expression and rewrote the file). The condition atom is
	 * skipped with a paren-depth scan, not a regex: `!(js && html5)`
	 * carries spaces INSIDE its parens, so only a depth-0 space ends
	 * the atom; an unbalanced fragment drives the depth negative, the
	 * scan runs to the end, no keyword is read and the answer is the
	 * safe `false`.
	 */
	private function condSpliceTailElseLedField(): Field {
		final verdict: Expr = condSpliceElseVerdictExpr();
		final conditionReader: CondReaders = CondConditionReader.of(_shape) ?? Context.fatalError(
			'HxAstPredLowering: the grammar declares no condition reader for the splice-tail atom', Context.currentPos()
		);
		final reader: Expr = macro $p{conditionReader.condition.split('.')};
		final blank: Expr = macro $p{conditionReader.blank.split('.')};
		final body: Expr = macro {
			final n: Int = raw.length;
			final i: Int = anyparse.runtime.CondCondition.skipConditionAtom(raw, 0, $reader, $blank);
			$verdict;
		};
		return predField(
			'_condSpliceTailElseLed', [{ name: 'raw', type: macro : String }],
			macro : Bool, body, 'True iff a token-splice fragment is an `else`-led if-chain continuation (paren-depth-aware atom skip).'
		);
	}

	/**
	 * The keyword-and-word-boundary verdict spliced at the tail of
	 * `_condSpliceTailElseLed`'s scan (`i` / `n` bound by the enclosing
	 * emitted block): `else` at `i` with a non-ident-char (or EOF)
	 * after it.
	 */
	private function condSpliceElseVerdictExpr(): Expr {
		final kwLen: Int = ELSE_KEYWORD.length;
		return macro {
			final after: Int = i + $v{kwLen};
			if (raw.substr(i, $v{kwLen}) != $v{ELSE_KEYWORD}) {
				false;
			} else if (after >= n) {
				true;
			} else {
				final nc: Int = StringTools.fastCodeAt(raw, after);
				!(
					(nc >= 'a'.code && nc <= 'z'.code)
					|| (nc >= 'A'.code && nc <= 'Z'.code)
					|| (nc >= '0'.code && nc <= '9'.code)
					|| nc == '_'.code
				);
			}
		};
	}

	/**
	 * `stmtNoSemi(s) → Bool` — HxStatement-level twin of
	 * `stmtExprNoSemi`: true iff a prior statement of shape `s` needs
	 * no trailing `;` before the next statement in a BlockBody Star.
	 * Consumed by the `@:sep(';', tailRelax, blockEnded('stmtNoSemi'))`
	 * parse gate AND the writer's between-element sep re-emission
	 * (both sides read the meta-named predicate).
	 *
	 *  - `ExprStmt(expr)` → `stmtExprNoSemi(expr)` (carve-out
	 *    semantics included). The Var-family ctors are NOT in the
	 *    unconditional set: their per-stmt `@:trailOpt(';')` is gone,
	 *    the BlockBody Star owns the trailing `;`, and answering FALSE
	 *    for a non-brace init is the signal that the Star must claim
	 *    the byte — the init walk delegates to `endsWithCloseBrace` OR
	 *    the wider parser-side worker (see `HxVarDecl` motivating
	 *    sources: `final isNegative = hasIndex(index) && { … }`,
	 *    `var wrappedCallB = () -> { … }`).
	 *  - `CondSpliceStmt` → recurse into the splice's shared `tail`
	 *    statement (the raw region contributes no terminator);
	 *    `OrphanElseStmt` → recurse into the payload (`else` adds no
	 *    terminator).
	 *  - The brace- / sep- / non-byte-terminated families
	 *    (`NO_SEMI_STMT_CTORS`) → true unconditionally.
	 */
	private function stmtNoSemiField(): Field {
		final varArm: Expr = {
			final ewcb: Expr = { expr: ECall(ident('endsWithCloseBrace'), [ident('_init')]), pos: Context.currentPos() };
			final wide: Expr = { expr: ECall(ident('_stmtExprNoSemiAt'), [ident('_init'), macro true]), pos: Context.currentPos() };
			macro {
				final _init = _d.init;
				_init != null && ($ewcb || $wide);
			};
		}
		final spliceTail: Expr = { expr: ECall(ident('stmtNoSemi'), [field(ident('_i'), 'tail')]), pos: Context.currentPos() };
		final body: Expr = nullSwitch(ident('s'), macro false, [
			caseBind(HX_STATEMENT, 'ExprStmt', [0 => '_e'], macro stmtExprNoSemi(_e)),
			caseBind(HX_STATEMENT, 'CondSpliceStmt', [0 => '_i'], spliceTail),
			caseBind(HX_STATEMENT, 'OrphanElseStmt', [0 => '_s'], macro stmtNoSemi(_s)),
			caseOf(HX_STATEMENT, NO_SEMI_STMT_CTORS, macro true),
			caseBindMulti(HX_STATEMENT, VAR_INIT_STMT_CTORS, [0 => '_d'], varArm)
		], macro false);
		return predField(
			'stmtNoSemi', [valueArg('s', HX_STATEMENT)],
			macro : Bool, body, 'True iff a prior BlockBody statement needs no `;` before the next one.'
		);
	}

	/**
	 * The `#if … #end` leaf-walker family over `HxConditionalDecl` —
	 * `betweenImportsTailLeafClassify` / `betweenImportsHeadLeafClassify`
	 * / `tailLeafKeepsBlankAfterConditional`, consumed by the
	 * between-cascade and after-conditional-block emissions in
	 * `TriviaEofLowering.triviaEofStarExpr` (the meta arg names the
	 * generated function). Each walks the conditional's branches to its
	 * TAIL leaf decl (`elseBody` → `elseifs[last..0].body` → `body`,
	 * last element of the FIRST non-empty branch in that priority) or
	 * its HEAD leaf (`body` → `elseifs[0..].body` → `elseBody`, first
	 * element), classifies the leaf via the direction's element
	 * classifier, and propagates `null` up for unrecognised leaves so
	 * the cascade treats the conditional as opaque. The strict
	 * "last/first branch wins" semantic matches what a positional
	 * trailing/leading-element walker owes the cascade: a conditional
	 * whose tail branch ends in a non-import must NOT classify as an
	 * import even when an earlier branch does.
	 */
	private function condLeafWalkerField(name: String, tail: Bool, classifier: String): Field {
		inline function cls(elem: Expr): Expr return { expr: ECall(ident(classifier), [elem]), pos: elem.pos };
		final clauseBody: Expr = field(starElem(HX_COND_DECL, 'elseifs', ident('_cl')), 'body');
		final body: Expr = if (tail) {
			final clsElse: Expr = cls(starElem(HX_COND_DECL, 'elseBody', macro _eb[_eb.length - 1]));
			final clsClause: Expr = cls(starElem(HX_ELSEIF_DECL, 'body', macro _cb[_cb.length - 1]));
			final clsBody: Expr = cls(starElem(HX_COND_DECL, 'body', macro _b[_b.length - 1]));
			macro {
				if (p == null) return null;
				final _eb = p.elseBody;
				if (_eb != null && _eb.length > 0) return $clsElse;
				final _els = p.elseifs;
				var _i: Int = _els.length - 1;
				while (_i >= 0) {
					final _cl = _els[_i];
					final _cb = $clauseBody;
					if (_cb.length > 0) return $clsClause;
					_i--;
				}
				final _b = p.body;
				_b.length > 0 ? $clsBody : null;
			};
		} else {
			final clsBody: Expr = cls(starElem(HX_COND_DECL, 'body', macro _b[0]));
			final clsClause: Expr = cls(starElem(HX_ELSEIF_DECL, 'body', macro _cb[0]));
			final clsElse: Expr = cls(starElem(HX_COND_DECL, 'elseBody', macro _eb[0]));
			macro {
				if (p == null) return null;
				final _b = p.body;
				if (_b.length > 0) return $clsBody;
				final _els = p.elseifs;
				var _i: Int = 0;
				while (_i < _els.length) {
					final _cl = _els[_i];
					final _cb = $clauseBody;
					if (_cb.length > 0) return $clsClause;
					_i++;
				}
				final _eb = p.elseBody;
				_eb != null && _eb.length > 0 ? $clsElse : null;
			};
		}
		return predField(
			name, [valueArg('p', HX_COND_DECL)],
			macro : Null<{ ctorName: String, path: String }>, body,
			'${tail ? 'Tail' : 'Head'}-leaf classification of a module-level conditional for the between/after cascades.'
		);
	}

	/**
	 * Element classifier for the between-imports walkers: unwraps one
	 * body-Star element's `.decl` and answers `{ctorName, path}` for
	 * the import / using family (positional-path ctors read arg 0, the
	 * alias ctors read the wrapped struct's `path` field), recurses
	 * into a nested `Conditional` via the SAME-direction walker, and
	 * answers `null` for everything else (cascade treats the
	 * conditional as opaque).
	 */
	private function importLeafClassifierField(name: String, walker: String): Field {
		final cases: Array<Case> = [
			caseBind(HX_DECL, CONDITIONAL_CTOR, [0 => '_c'], { expr: ECall(ident(walker), [ident('_c')]), pos: Context.currentPos() })
		];
		for (c in IMPORT_PATH_CTORS) cases.push(caseBind(HX_DECL, c, [0 => '_p'], macro { ctorName: $v{c}, path: _p }));
		for (c in IMPORT_ALIAS_CTORS) cases.push(caseBind(HX_DECL, c, [0 => '_a'], macro { ctorName: $v{c}, path: _a.path }));
		final body: Expr = sw(field(ident('e'), 'decl'), cases, macro null);
		return predField(
			name, [bareArg('e', HX_TOP_LEVEL_DECL)],
			macro : Null<{ ctorName: String, path: String }>, body,
			'Import/using leaf classification of one conditional body element (null = opaque).'
		);
	}

	/**
	 * Leaf classifier for `tailLeafKeepsBlankAfterConditional` — same
	 * element-unwrap path as the import classifiers but the broader
	 * `KEEPS_BLANK_CTORS` set (import / using family AND type-level
	 * decls; the consumer gate only reads nullness, the ctor name is
	 * informational). Recurses tail-first into a nested `Conditional`.
	 */
	private function keepsBlankLeafClassifierField(): Field {
		final cases: Array<Case> = [
			caseBind(
				HX_DECL, CONDITIONAL_CTOR, [0 => '_c'],
				{ expr: ECall(ident('tailLeafKeepsBlankAfterConditional'), [ident('_c')]), pos: Context.currentPos() }
			)
		];
		for (c in KEEPS_BLANK_CTORS) cases.push(caseOf(HX_DECL, [c], macro { ctorName: $v{c}, path: '' }));
		final body: Expr = sw(field(ident('e'), 'decl'), cases, macro null);
		return predField(
			'_classifyKeepsBlankLeaf', [bareArg('e', HX_TOP_LEVEL_DECL)],
			macro : Null<{ ctorName: String, path: String }>, body,
			'Keep-blank leaf classification of one conditional body element (non-null = fork keeps a blank).'
		);
	}

	/**
	 * Classify a `HxExpr.ArrayExpr` by its first element so the writer picks the matching
	 * `whitespace.bracketConfig.*` inner-padding policy and the matching wrap cascade. One
	 * grammar ctor covers three fork bracket kinds; the distinction lives in the first element
	 * shape: a `HxComprehension.GENERATOR_CTORS` constructor as the BARE first element →
	 * comprehension (2); `Arrow` (`k => v`) as the first element, reached through any run of the
	 * transparent wrappers `ParenExpr` / `MetaExpr` / `ConditionalExpr` / `ConditionalArgs` →
	 * map literal (1); anything else, or a null first element → array literal (0).
	 *
	 * Why a wrapper is transparent to the MAP answer and opaque to the COMPREHENSION one:
	 * `@:foo k => v`, `(k => v)` and a `#if`-guarded `k => v` are all still map ENTRIES — the
	 * wrapper decorates the entry, not the list. A generator ctor behind a wrapper is not an
	 * array comprehension at all but a `for` / `while` EXPRESSION used as an element, so the
	 * recursion clamps every wrapped answer to 1-or-0 — where the fork lands too: its
	 * `determinBkChildren` returns `Comprehension` only when the first non-comment CHILD TOKEN of
	 * `[` is `for` / `while`. The paren form does not compile (`Unexpected =>`); it is carried
	 * anyway so the bracket kind does not flip while an edit is half-typed.
	 *
	 * Consumed by `@:fmt(bracketKindPad)` emission (`WriterLowering.arrayBracketInsidePolicySpace`:
	 * 1 → `mapLiteralBrackets*`, 2 → `comprehensionBrackets*`, default → `arrayLiteralBrackets*`)
	 * and by `@:fmt(mapWrapRules(…))` (`WriterLowering.mapWrapFor`: kind 1 → `wrapping.mapWrap`,
	 * else `wrapping.arrayWrap`). Two knobs, ONE answer — a list that is a map to the padding and
	 * an array to the cascade would read as arbitrary.
	 *
	 * What still diverges from the fork token scan (which looks for ANY `=>` at BRACKET depth 0):
	 * a list whose arrow is not on the FIRST element (`[x, a => b]`); an arrow nested deeper than
	 * a wrapper chain (`[c ? (a => b) : (c => d)]`); and an arrow that lives only in an `#elseif`
	 * branch, which neither conditional arm walks. Closing the first needs the whole ELEMENT
	 * LIST, and every call site hands over the first element alone; closing the second needs a
	 * general subtree walk that stops at every nested `[`. Neither buys a shape that compiles as
	 * Haxe, so both stay open. The `#elseif` tail does compile and is open only for want of a
	 * fixture — two LOOPS, not two reads: `elseifs` is an array, and each `HxElseifCommaList` carries
	 * a body list of its own.
	 */
	private function arrayBracketKindField(): Field {
		inline function rec(e: Expr): Expr return { expr: ECall(ident('arrayBracketKind'), [e]), pos: Context.currentPos() };
		// Only the MAP answer survives a wrapper. A generator ctor reached
		// through one is not an array comprehension but a `for`/`while`
		// EXPRESSION used as an element — `[(for (k in ks) k)]` is a
		// parenthesised loop, `[#if flag for (k in ks) k #end]` a guarded
		// one — and the comprehension padding would be a lie about the
		// construct. A wrapped `k => v` is still a map entry, so 1 rides
		// out.
		// The `o -> mapOnly(o)` spelling at the `metaOperandCase` arm below is
		// load-bearing, not noise a bind-style cleanup may collapse: Haxe
		// refuses a closure ON an inline local function, so passing `mapOnly`
		// itself is `Cannot create closure on inline closure`. Calling it from
		// inside a fresh lambda is what compiles.
		inline function mapOnly(e: Expr): Expr {
			final kindCall: Expr = rec(e);
			return macro $kindCall == 1 ? 1 : 0;
		}
		final condExprArm: Expr = macro {
			final _x = _ce.elseExpr;
			final _k = ${mapOnly(field(ident('_ce'), 'expr'))};
			_k == 0 && _x != null ? ${mapOnly(ident('_x'))} : _k;
		};
		final condArgsArm: Expr = macro {
			final _b = _ca.body;
			final _k = _b.length > 0 ? ${mapOnly(starElem(HX_COND_ARGS, 'body', macro _b[0]))} : 0;
			if (_k == 1) {
				1;
			} else {
				final _eb = _ca.elseBody;
				if (_eb == null || _eb.length == 0)
					0;
				else
					${mapOnly(starElem(HX_COND_ARGS, 'elseBody', macro _eb[0]))};
			}
		};
		final body: Expr = nullSwitch(ident('e'), macro 0, [
			caseOf(HX_EXPR, ['Arrow'], macro 1),
			caseOf(HX_EXPR, HxComprehension.GENERATOR_CTORS, macro 2),
			caseBind(HX_EXPR, 'ParenExpr', [0 => '_p'], mapOnly(ident('_p'))),
			metaOperandCase(o -> mapOnly(o)),
			caseBind(HX_EXPR, 'ConditionalExpr', [0 => '_ce'], condExprArm),
			caseBind(HX_EXPR, 'ConditionalArgs', [0 => '_ca'], condArgsArm)
		], macro 0);
		return predField(
			'arrayBracketKind', [valueArg('e', HX_EXPR)],
			macro : Int, body,
			'Bracket kind of an array-`[…]` ctor by its first element, through wrappers: 1 map, 2 comprehension, 0 array.'
		);
	}

	/**
	 * `case MetaExpr(_m):` with `body` applied to the ANNOTATED OPERAND —
	 * the transparent-wrapper arm the three recursive predicates in THIS
	 * class need (`endsWithCloseBrace`, `stmtExprNoSemiAt`,
	 * `arrayBracketKind`). The ctor and the operand field it hides behind
	 * are spelled once here, so a grammar rename cannot leave one of them
	 * reading `@:meta expr` as an opaque node while the others see through
	 * it.
	 *
	 * That guarantee stops at the class boundary: the sibling lowering
	 * `HxCasePredLowering.caseBodyControlFlowExprField` carries a FOURTH
	 * copy of the same unwrap and does not call this. Hoisting the helper
	 * to `AstPredLowering` would close that and break the
	 * grammar-as-plugin invariant — the ctor name would move into
	 * `anyparse.macro` — so a fifth copy, if one is ever needed, wants a
	 * grammar-side shared home, not the base class.
	 */
	private function metaOperandCase(body: Expr -> Expr): Case {
		return caseBind(HX_EXPR, 'MetaExpr', [0 => '_m'], body(field(ident('_m'), 'expr')));
	}

	/**
	 * `complexItemKinds` — the per-element complexity classification a
	 * delimited list hands `WrapList`'s `complexItemKinds` axis. The
	 * classifier itself is `HxComplexItems`; this entry is what makes it
	 * REACHABLE from the grammar-agnostic writer lowering, which addresses
	 * the marker class by the `AstPreds` naming convention and never the
	 * grammar type. Before it, `WriterLowering` and `TriviaSepLowering`
	 * each spelled `anyparse.grammar.haxe.glue.HxComplexItems.kinds` in the
	 * code they emit — the last two grammar names left in `anyparse.macro`.
	 *
	 * Untyped `Array<Any>` rather than a per-mode element type: the
	 * classifier is reflective by design (see `HxComplexItems`), takes both
	 * the bare node and the `Trivial<T>` wrapper, and the call sites hold
	 * the element array untyped. What differs per family is the weight it
	 * judges a container by: each marker class hands in its own generated
	 * `exprLayoutWeight`, and only an expression node of that family reaches it.
	 */
	private function complexItemKindsField(): Field {
		return predField(
			'complexItemKinds', [{ name: 'elements', type: macro : Array<Any> }],
			macro : Array<Int>,
			macro anyparse.grammar.haxe.glue.HxComplexItems.kinds(elements, n -> exprLayoutWeight(cast n), ${itemKindCtorsExpr()}),
			'One complexity code per element of a delimited list, for `WrapList`\'s `complexItemKinds` axis.'
		);
	}

	/**
	 * `containerItemKinds(elements) → Array<Null<Array<Int>>>` — forwards to `HxComplexItems.containerItemKinds`, the
	 * per-element item codes of a container element that `WrapRules.containerItemWrap` weighs. Untyped for the same
	 * reason as `complexItemKindsField`.
	 */
	private function containerItemKindsField(): Field {
		return predField(
			'containerItemKinds', [{ name: 'elements', type: macro : Array<Any> }],
			macro : Array<Null<Array<Int>>>,
			macro anyparse.grammar.haxe.glue.HxComplexItems.containerItemKinds(
				elements, n -> exprLayoutWeight(cast n), ${itemKindCtorsExpr()}
			),
			'The own item codes of each container element of a delimited list, for `WrapList`\'s `containerItemKinds` axis.'
		);
	}

	/**
	 * `ternaryBranchHoldsMultilineBlock(e) → Bool` — the `@:fmt(multilineBranchInline)` predicate on
	 * `HxExpr.Ternary`, forwarding to `HxTernaryBranchBlocks.holdsMultilineBlock`. The constructors
	 * that print their first operand first are read off the grammar's own operator annotations
	 * (`@:infix` / `@:postfix` / `@:ternary`), so no operator table can drift from it.
	 */
	private function ternaryBranchHoldsMultilineBlockField(): Field {
		final exprRule: ShapeNode = _shape.rules[HX_EXPR]
			?? Context.fatalError('HxAstPredLowering: $HX_EXPR is not a rule', Context.currentPos());
		final leftOperandCtors: Array<String> = [
			for (branch in exprRule.children)
				if (
					MetaInspect.hasMeta(branch, ':infix')
					|| MetaInspect.hasMeta(branch, ':postfix')
					|| MetaInspect.hasMeta(branch, ':ternary')
				)
					(branch.annotations.get(AnnotationKeys.BASE_CTOR): String)
		];
		return predField(
			'ternaryBranchHoldsMultilineBlock', [valueArg('e', HX_EXPR)],
			macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.holdsMultilineBlock(e, $v{leftOperandCtors}),
			'True iff a ternary operand holds a multi-line block outside the brace or bracket group it opens with.'
		);
	}

	/**
	 * A function body that is absent, `;`, or a `{}` holding neither a statement nor a comment —
	 * haxe-formatter's `hasEmptyFunctionBody`. `@:fmt(bodyAwareCompactIndent(...))` reads it: a wrapped
	 * signature over an empty body takes no additional continuation indent.
	 */
	private function fnBodyEmptyField(name: String, rule: String, emptyCtors: Array<String>): Field {
		final cases: Array<Case> = [caseBind(rule, 'BlockBody', [0 => 'blk'], fnBlockEmptyExpr(ident('blk')))];
		if (emptyCtors.length > 0) cases.push(caseOf(rule, emptyCtors, macro true));
		return predField(
			name, [valueArg('b', rule)],
			macro : Bool, nullSwitch(ident('b'), macro true, cases, macro false),
			'True iff a function body is absent, `;`, or a `{}` holding no statement and no comment.'
		);
	}

	/** `{}` with no statement — and, where the block carries trivia, no comment after `{` or before `}`. */
	private function fnBlockEmptyExpr(block: Expr): Expr {
		final stmts: Expr = field(block, FN_BLOCK_STMTS);
		if (!isTriviaBearing(HX_FN_BLOCK)) return macro $stmts.length == 0;
		final openComment: Expr = field(block, FN_BLOCK_STMTS + TriviaTypeSynth.TRAILING_OPEN_SUFFIX);
		final closeComments: Expr = field(block, FN_BLOCK_STMTS + TriviaTypeSynth.TRAILING_LEADING_SUFFIX);
		return macro $stmts.length == 0 && $openComment == null && $closeComments.length == 0;
	}

	/**
	 * `anonMemberNoSep(m) → Bool` — true iff an anonymous-structure-type member needs no `,`
	 * before the next one: a `#if … #end` field region (its separators live inside the region),
	 * or a `var` / `final` field whose last token is `}` (Haxe's class notation takes `}` for the
	 * `;`). Consumed by `HxType.Anon`'s
	 * `@:sepAlt(';', selfEnded('anonMemberNoSep'))` parse gate; a field that consumed its own
	 * `;` is waived by the loop's byte check, not here.
	 */
	private function anonMemberNoSepField(): Field {
		final varBody: Expr = { expr: ECall(ident('_anonVarBodyEndsWithBrace'), [ident('_b')]), pos: Context.currentPos() };
		final body: Expr = macro m == null
			? false
			: ${nullSwitch(field(ident('m'), 'field'), macro false, [
				caseOf(HX_ANON_FIELD, ['Conditional'], macro true),
				caseBindMulti(HX_ANON_FIELD, ['VarField', 'FinalField'], [0 => '_b'], varBody)
			], macro false)};
		return predField(
			'anonMemberNoSep', [valueArg('m', HX_ANON_MEMBER)],
			macro : Bool, body, 'True iff an anon-type member needs no `,` before the next one.'
		);
	}

	/** `_anonVarBodyEndsWithBrace(b)` — the `var` / `final` anon field's declared type ends with `}`. */
	private function anonVarBodyEndsWithBraceField(): Field {
		final decl: Expr = { expr: ECall(ident(TYPE_ENDS_WITH_BRACE), [field(ident('_d'), TYPE_FIELD)]), pos: Context.currentPos() };
		final body: Expr = nullSwitch(
			ident('b'), macro false,
			[caseBindMulti(HX_ANON_VAR_BODY, ['Optional', 'Plain'], [0 => '_d'], decl)],
			macro false
		);
		return predField(
			'_anonVarBodyEndsWithBrace', [valueArg('b', HX_ANON_VAR_BODY)],
			macro : Bool, body, 'True iff a class-notation anon field ends with `}`.'
		);
	}

	/**
	 * `_typeEndsWithBrace(t)` — a type expression whose last token is `}`: an anonymous structure,
	 * or a function type whose return type is one.
	 */
	private function typeEndsWithBraceField(): Field {
		inline function rec(e: Expr): Expr return { expr: ECall(ident(TYPE_ENDS_WITH_BRACE), [e]), pos: e.pos };
		final body: Expr = nullSwitch(ident('t'), macro false, [
			caseOf(HX_TYPE, ['Anon'], macro true),
			caseBind(HX_TYPE, 'Arrow', [1 => '_r'], rec(ident('_r'))),
			caseBind(HX_TYPE, 'Intersection', [1 => '_r'], rec(ident('_r'))),
			caseBind(HX_TYPE, 'ArrowFn', [0 => '_f'], rec(field(ident('_f'), 'ret')))
		], macro false);
		return predField(TYPE_ENDS_WITH_BRACE, [valueArg('t', HX_TYPE)], macro : Bool, body, 'True iff a type expression ends with `}`.');
	}

	/**
	 * `memberBeyondValue` — whether an abstract body member is something besides a value: a method, a property (a field
	 * with an accessor clause) or a `static` member. A value is a non-static `var` / `final` with no accessors.
	 */
	private function memberBeyondValueField(): Field {
		final isStatic: Expr = sw(
			starElem(HX_MEMBER_DECL, 'modifiers', ident('_x')), [caseOf(HX_MEMBER_MODIFIER, ['Static'], macro true)], macro false
		);
		inline function beyond(e: Expr): Expr return { expr: ECall(ident(MEMBER_BEYOND_VALUE), [e]), pos: Context.currentPos() };
		final thenBody: Expr = macro Lambda.exists(_c.body, _b -> ${beyond(starElem(HX_CONDITIONAL_MEMBER, 'body', macro _b))});
		final elseifBody: Expr = macro Lambda.exists(
			_c.elseifs,
			_e ->
				Lambda.exists(
					${field(starElem(HX_CONDITIONAL_MEMBER, 'elseifs', macro _e), 'body')},
					_b -> ${beyond(starElem(HX_ELSEIF_MEMBER, 'body', macro _b))}
				)
		);
		final elseBody: Expr = macro _c.elseBody != null
			&& Lambda.exists(_c.elseBody, _b -> ${beyond(starElem(HX_CONDITIONAL_MEMBER, 'elseBody', macro _b))});
		final isMethodOrProperty: Expr = nullSwitch(field(ident('md'), 'member'), macro false, [
			caseOf(HX_CLASS_MEMBER, FN_MEMBER_CTORS, macro true),
			caseBindMulti(HX_CLASS_MEMBER, FIELD_MEMBER_CTORS, [0 => '_v'], macro _v.access != null),
			caseBind(HX_CLASS_MEMBER, CONDITIONAL_CTOR, [0 => '_c'], macro $thenBody || $elseifBody || $elseBody)
		], macro false);
		return predField(
			MEMBER_BEYOND_VALUE, [bareArg('md', HX_MEMBER_DECL)],
			macro : Bool, macro Lambda.exists(md.modifiers, _x -> $isStatic) || $isMethodOrProperty,
			'True iff an abstract body member is a method, a property or a `static` member.'
		);
	}

	/**
	 * `abstractBodyBeyondValues` — whether an abstract body is more than a list of values: a member is beyond a value
	 * (`memberBeyondValue`) or a line comment above one labels a group. Read by `HxDecl.EnumAbstractDecl`'s
	 * `@:fmt(propagateEnumAbstractContext(...))`; a doc comment is not such
	 * a member, and a `#if` region is one only through the members it holds.
	 */
	private function abstractBodyBeyondValuesField(): Field {
		final lineLed: Expr = starElemWrapped(HX_ABSTRACT_DECL, 'members')
			? macro anyparse.format.MemberGap.lineCommentLed(_m.leadingComments) : macro false;
		final member: Expr = {
			expr: ECall(ident(MEMBER_BEYOND_VALUE), [starElem(HX_ABSTRACT_DECL, 'members', ident('_m'))]),
			pos: Context.currentPos()
		};
		return predField(
			'abstractBodyBeyondValues', [valueArg('d', HX_ABSTRACT_DECL)],
			macro : Bool, macro d != null && Lambda.exists(d.members, _m -> $lineLed || $member),
			'True iff an abstract body holds a method, a property, a `static` member or a line comment above a member.'
		);
	}

	/**
	 * `name(m)`: no argument, or exactly one that weighs at most `max` and does not span lines. `metadataIsSimple` (up to a
	 * call) is the metadata the `Fit` line-end policy may place by width alone; `metadataIsShort` (up to an expression, so no
	 * call) the one that may join other metadata on a line. A raw `PlainMeta` and a `#if` region are neither.
	 */
	private function metadataIsSimpleField(name: String, max: Int, doc: String): Field {
		final args: Expr = field(ident('_c'), 'args');
		final first: Expr = starElem(HX_META_CALL_ARGS, 'args', macro $args[0]);
		final spans: Expr = { expr: ECall(ident(META_ARG_SPANS_LINES), [first]), pos: Context.currentPos() };
		final body: Expr = nullSwitch(ident('m'), macro false, [
			caseOf(HX_METADATA, ['Meta'], macro true),
			caseBind(
				HX_METADATA, 'MetaCall', [0 => '_c'],
				macro $args.length == 0 || ($args.length == 1 && metadataLayoutWeight(m) <= $v{max} && !$spans)
			)
		], macro false);
		return predField(name, [valueArg('m', HX_METADATA)], macro : Bool, body, doc);
	}

	/**
	 * Whether a member's modifier run opens with a conditional region that is not simple. A simple region has no `#elseif`,
	 * one test for its condition, one keyword in its `#if` branch, at most one keyword or simple metadata in its `#else`,
	 * and no comment on any of them: the shape that may share the line of the metadata before it.
	 */
	private function modifiersLeadWithComplexRegionField(): Field {
		final prefix: String = 'anyparse.grammar.haxe.cond.HxCondModPrefix';
		final inner: String = ShapeBuilder.instancePath('anyparse.grammar.haxe.cond.HxConditionalInline', [prefix]);
		// A comment is a trivia slot of the element, so it exists only where the Star's elements carry trivia.
		final uncommented: (Expr, String) -> Expr = (elem, fieldName) ->
			starElemWrapped(inner, fieldName) ? macro $elem.leadingComments.length == 0 && $elem.trailingComment == null : macro true;
		final ifElem: Expr = starElem(inner, 'body', macro _i.body[0]);
		final elseElem: Expr = starElem(inner, 'elseBody', macro _e[0]);
		final ifKeyword: Expr = nullSwitch(ifElem, macro false, [caseOf(prefix, ['Conditional', 'Meta'], macro false)], macro true);
		final elseOne: Expr = nullSwitch(elseElem, macro false, [
			caseOf(prefix, ['Conditional'], macro false),
			caseBind(prefix, 'Meta', [0 => '_m'], macro metadataIsSimple(_m))
		], macro true);
		final ifClean: Expr = uncommented(macro _i.body[0], 'body');
		final elseClean: Expr = uncommented(macro _e[0], 'elseBody');
		final elseSimple: Expr = macro switch _i.elseBody {
			case null: true;
			case _e:
				_e.length == 1 && $elseOne && $elseClean;
		};
		final simple: Expr = macro _i.elseifs.length == 0
			&& anyparse.grammar.haxe.cond.HxCondExprReader.isOneTest(_i.cond)
			&& _i.body.length == 1 && $ifKeyword && $ifClean && $elseSimple;
		return modifiersLeadWithRegionField(
			'modifiersLeadWithComplexRegion', macro !$simple,
			'True iff a member\'s modifiers open with a conditional region of more than one test, branch or element, or with a comment.'
		);
	}

	/**
	 * `name(m)`: a member's modifiers open with a conditional region `_i` for which `test` holds, or the member itself is a
	 * conditional region of whole declarations that follows the metadata directly (no modifier between), which starts its own
	 * line. A modifier before the region keeps the metadata on the modifier's line. `modifiersLeadWithRegion`
	 * (any region) keeps a short metadata that shares its line with another one off such a region's line under `Fit`.
	 */
	private function modifiersLeadWithRegionField(name: String, test: Expr, doc: String): Field {
		final first: Expr = starElem(HX_MEMBER_DECL, 'modifiers', macro m.modifiers[0]);
		final region: Expr = nullSwitch(
			first, macro false,
			[caseBind(HX_MEMBER_MODIFIER, CONDITIONAL_CTOR, [0 => '_i'], test)],
			macro false
		);
		final declarations: Expr = nullSwitch(field(ident('m'), 'member'), macro false, [
			caseOf(HX_CLASS_MEMBER, [CONDITIONAL_CTOR, 'CondClosedMember', 'CondSpliceMember'], macro true)
		], macro false);
		return predField(
			name, [valueArg('m', HX_MEMBER_DECL)],
			macro : Bool, macro m != null && ((m.modifiers.length > 0 && $region) || (m.modifiers.length == 0 && $declarations)), doc
		);
	}

	/**
	 * `typeParamItemCount(elements) → Int` — forwards to `HxTypeParamItems.count`, the number of elements of a delimited list
	 * whose declared type carries type parameters. Untyped for the same reason as `complexItemKindsField`.
	 */
	private function typeParamItemCountField(): Field {
		return predField(
			'typeParamItemCount', [{ name: 'items', type: macro : Array<Any> }],
			macro : Int, macro anyparse.grammar.haxe.glue.HxTypeParamItems.count(items),
			'How many elements of a delimited list declare a type with type parameters, for `WrapList`\'s `typeParamItemCount` axis.'
		);
	}

	/**
	 * `moduleHoldsOnlyTypedefs(decls) → Bool` — forwards to `HxModuleOnlyTypedefs.holds`, whether every top-level element of a
	 * module is a typedef (or a `package` / `import` / `using` line). Untyped for the same reason as `complexItemKindsField`.
	 */
	private function moduleOnlyTypedefsField(): Field {
		return predField(
			'moduleHoldsOnlyTypedefs', [{ name: 'decls', type: macro : Array<Any> }],
			macro : Bool, macro anyparse.grammar.haxe.glue.HxModuleOnlyTypedefs.holds(decls),
			'Whether a module declares nothing but typedefs, for `WrapList`\'s `moduleOnlyTypedefs` axis.'
		);
	}

	/**
	 * `typedefBodyEndsWithBrace(d)` — the WRITTEN right-hand side of a typedef ends with `}`: the last
	 * operand of its type. Read on the AST the writer receives, so a fixer that turns a brace body into
	 * an intersection keeps its `;`.
	 */
	private function typedefBodyEndsWithBraceField(): Field {
		final headType: Expr = { expr: ECall(ident(TYPE_ENDS_WITH_BRACE), [field(ident('d'), TYPE_FIELD)]), pos: Context.currentPos() };
		return predField(
			'typedefBodyEndsWithBrace', [valueArg('d', HX_TYPEDEF_DECL)],
			macro : Bool, macro d != null && $headType, 'True iff the written right-hand side of a typedef ends with `}`.'
		);
	}

	/**
	 * The corners of a metadata argument its weight does not see: a function or a container literal (`HxComplexItems`), a
	 * non-empty block anywhere (`HxTernaryBranchBlocks`), a string spanning lines or an `if` is laid out over lines of its own,
	 * so it keeps its metadata off a shared line whatever it weighs. The search descends a call and every constructor whose
	 * operands are all expressions (operators, ternary, cast, parentheses), read off the grammar so no table can drift from it.
	 */
	private function metaArgSpansLinesField(): Field {
		final exprRule: ShapeNode = _shape.rules[HX_EXPR]
			?? Context.fatalError('HxAstPredLowering: $HX_EXPR is not a rule', Context.currentPos());
		final spans: Expr -> Expr = arg -> { expr: ECall(ident(META_ARG_SPANS_LINES), [arg]), pos: Context.currentPos() };
		final segment: Expr = starElem(HX_INTERP_STRING, 'parts', ident('_p'));
		final literalBreaks: Expr = sw(segment, [
			caseBind(HX_STRING_SEGMENT, 'Literal', [0 => '_l'], macro StringTools.contains(_l, '\n'))
		], macro false);
		final cases: Array<Case> = [
			caseOf(HX_EXPR, ['IfExpr'], macro true),
			caseBind(HX_EXPR, 'DoubleStringExpr', [0 => '_d'], macro StringTools.contains(_d, '\n')),
			caseBind(HX_EXPR, 'SingleStringExpr', [0 => '_s'], macro _s != null && Lambda.exists(_s.parts, _p -> $literalBreaks)),
			caseBind(
				HX_EXPR, 'Call', [0 => '_f', 1 => '_a'],
				macro ${spans(ident('_f'))} || Lambda.exists(_a, _x -> ${spans(ctorStarElem(HX_EXPR, 'Call', macro _x))})
			)
		];
		for (branch in exprRule.children) {
			if (branch.children.length == 0) continue;
			if (branch.children.filter(c -> c.annotations.get(AnnotationKeys.BASE_REF) != HX_EXPR).length > 0) continue;
			final binds: Map<Int, String> = [ for (i in 0...branch.children.length) i => '_o$i' ];
			final operands: Array<Expr> = [ for (i in 0...branch.children.length) spans(ident('_o$i')) ];
			final any: Expr = operands.slice(1).fold((o, acc) -> macro $acc || $o, operands[0]);
			cases.push(caseBind(HX_EXPR, branch.annotations.get(AnnotationKeys.BASE_CTOR), binds, any));
		}
		final container: Expr = macro {
			final _k: Int = anyparse.grammar.haxe.glue.HxComplexItems.kinds(
				[(e: Any)], n -> exprLayoutWeight(cast n), ${itemKindCtorsExpr()}
			)[0];
			(_k != anyparse.grammar.haxe.glue.HxComplexItems.NONE && _k != anyparse.grammar.haxe.glue.HxComplexItems.CALL)
				|| anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.holdsNonEmptyBlock(e);
		};
		return predField(
			META_ARG_SPANS_LINES, [valueArg('e', HX_EXPR)],
			macro : Bool, nullSwitch(ident('e'), macro false, cases, container),
			'True iff a metadata argument holds a function, a container literal, a non-empty block, a string spanning lines or an if.'
		);
	}

	/**
	 * The `HxComplexItems.ItemKindCtors` table as a value expression: each expression constructor under the kind its
	 * `@:fmt(itemKind('call' | 'container' | 'lambda'))` tag names, so no constructor-name table lives in the glue. An unknown
	 * kind is fatal.
	 */
	private function itemKindCtorsExpr(): Expr {
		final exprRule: ShapeNode = _shape.rules[HX_EXPR]
			?? Context.fatalError('HxAstPredLowering: $HX_EXPR is not a rule', Context.currentPos());
		final kinds: Array<String> = ['call', 'container', 'lambda'];
		for (branch in exprRule.children) {
			final kind: Null<String> = MetaInspect.fmtReadString(branch, 'itemKind');
			if (kind != null && !kinds.contains(kind))
				Context.fatalError(
					'HxAstPredLowering: unknown itemKind \'$kind\' on ${branch.annotations.get(AnnotationKeys.BASE_CTOR)}',
					Context.currentPos()
				);
		}
		final ctorsOf: String -> Array<String> = kind ->
			[
				for (branch in exprRule.children)
					if (MetaInspect.fmtReadString(branch, 'itemKind') == kind) (branch.annotations.get(AnnotationKeys.BASE_CTOR): String)
			];
		return macro $v{{ call: ctorsOf('call'), container: ctorsOf('container'), lambda: ctorsOf('lambda') }};
	}

	/**
	 * `ternaryBranchIsNestedTernary(e) → Bool` — true iff `e` is a ternary or parentheses that hold nothing else.
	 * One deeper, inside an argument or a field, is not the branch's own shape.
	 */
	private function ternaryBranchIsNestedTernaryField(): Field {
		final inner: Expr = { expr: ECall(ident('ternaryBranchIsNestedTernary'), [ident('_i')]), pos: Context.currentPos() };
		final body: Expr = nullSwitch(ident('e'), macro false, [
			caseOf(HX_EXPR, ['Ternary'], macro true),
			caseBind(HX_EXPR, 'ParenExpr', [0 => '_i'], inner)
		], macro false);
		return predField(
			'ternaryBranchIsNestedTernary', [valueArg('e', HX_EXPR)],
			macro : Bool, body, 'True iff a ternary operand is itself a ternary, in parens or not.'
		);
	}

}
#end
