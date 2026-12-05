package anyparse.format;

using Lambda;
using StringTools;

/**
 * Runtime support for the `dropSingleStmtBraces` writer knob (JSON
 * `whitespace.bracesConfig.singleStatementBraces: "remove"`).
 *
 * `unwrapStmt` is spliced by `WriterLowering` around the body value of every field
 * carrying `@:fmt(dropSingleStmtBraces)` — the `if`, `for`, `while` and `do-while`
 * bodies, trivia mode only — and its own doc holds the fail-closed gates that
 * decide each splice.
 *
 * The values are trivia-synthesised enums reached as `Dynamic` through enum
 * reflection, so this module never references a `Context.defineModule`-synthesised
 * type; the positional parameter layout it depends on is locked by unit tests, and
 * a block's `stmts` elements are `Trivial` wrappers whose field access is portable.
 * The module is grammar-agnostic by package and Haxe by content —
 * `docs/decisions.md` records why its ctor-name literals have no kind-name seam to
 * move onto.
 */
@:nullSafety(Strict) class SingleStmtBraces {

	/** A trivia block ctor's positional layout: its open-brace comment slot, and the arity that carries one. */
	private static inline final OPEN_TRAILING_INDEX: Int = 2;

	private static inline final OPEN_TRAILING_ARITY: Int = 6;

	/** Value ctors a symmetry wrap must leave alone: a brace-LED value re-opens `{` in statement position. */
	private static final TRY_WRAP_SKIP_CTORS: Array<String> = ['ObjectLit'];

	/** The last-body kinds whose expression form leaves the closing `;` to the bare statement `try` (`staysStatementTry`). */
	private static final STATEMENT_TRY_TAIL_CTORS: Array<String> = [
		'ExprStmt',
		'ReturnStmt',
		'VoidReturnStmt',
		'ThrowStmt',
		'BreakStmt',
		'ContinueStmt',
		'DoWhileStmt'
	];

	/**
	 * Statement ctors the gate-7 WRAP direction leaves alone - the keyword-headed
	 * else bodies. `} else if (c) {` and `} else switch s {` are idioms the writer
	 * glues to the `else` line on purpose (`opt.elseIf` / `opt.elseSwitch`), and
	 * each already closes on a `}` of its own, so the pair reads symmetric without
	 * a second brace layer. Wrapping the `if` one would also rebuild the exact
	 * `else { if … }` shape the `collapsible-else-if` rule exists to remove.
	 *
	 * A loop or a `try` in the same position is deliberately NOT here: neither is
	 * an `else <keyword>` idiom the writer glues, and a bare loop body leaves the
	 * pair genuinely asymmetric.
	 *
	 * More Haxe ctor names in a grammar-agnostic package - they share the missing
	 * kind-name seam `docs/decisions.md` records for this module.
	 */
	private static final SYMMETRY_WRAP_SKIP_CTORS: Array<String> = ['IfStmt', 'SwitchStmt', 'SwitchStmtBare'];

	/**
	 * The expression ctors of a quotation's splice (`$e`, `$e{…}`, `${…}`) - the writer's twin of
	 * `RefShape.spliceKinds`, sharing the missing kind-name seam `SYMMETRY_WRAP_SKIP_CTORS` names.
	 */
	private static final SPLICE_CTORS: Array<String> = ['DollarIdentExpr', 'DollarReifExpr', 'DollarBlockExpr'];

	/**
	 * The loop ctors gate 8 braces in then-position before an `else` - the writer's twin of
	 * `RefShape.loopStatementKinds`, sharing the missing kind-name seam `SYMMETRY_WRAP_SKIP_CTORS` names.
	 */
	private static final ELSE_GUARDED_LOOP_CTORS: Array<String> = ['ForStmt', 'WhileStmt'];

	/**
	 * Return the block's single inner statement when every gate below passes, so the
	 * writer emits `if (cond) return x;` instead of `if (cond) { return x; }`, and
	 * return the body unchanged in every other case.
	 *
	 * A wrong drop changes semantics, so every gate fails CLOSED — it keeps the braces:
	 *
	 *  1. exactly one statement in the block;
	 *  2. no comment in a brace-owned slot the bare statement cannot carry. A same-line
	 *     element `trailingComment` and the block's `openTrailing` comment travel with
	 *     the statement instead, folding after its `;` rather than onto the header line,
	 *     where a glued body would comment itself out; the fold site is ONE slot, so a
	 *     block carrying both keeps its braces;
	 *  3. the inner statement must self-terminate standalone — a `@:trailOpt(';')` kind
	 *     only when its own `trailPresent` is true, since the braceless form would not
	 *     re-parse before a `}`; declarations are excluded outright, their braces scope
	 *     the binding;
	 *  4. dangling else: under a trailing `else` the braces stay unless the de-braced
	 *     rendering ends on something that SEALS an inner `if`. The test walks the
	 *     trailing SPINE, not the subtree — a closing `)` / `]` / `}` seals, the
	 *     statement's own `;` does not (Haxe absorbs a `;` before `else`), a trailing
	 *     `if` with its own `else` continues the walk into that branch, a raw
	 *     conditional-compilation region is opaque and always dangerous, and a ctor the
	 *     walk does not model falls back to the whole-subtree scan;
	 *  5. `suppress` applies that same spine test to a nested unwrap inside the then-body
	 *     of an `if` whose `else` sibling renders bare; position within the then-body is
	 *     over-approximated to "on the spine", and a brace-bearing then-body seals itself
	 *     and never arms the frame;
	 *  6. `hasTrailingSemi` — a redundant trailing `;` on the enclosing statement, which
	 *     the writer keeps (removing it is the `empty-statement` lint's job), so the
	 *     braces stay rather than leave `x;;`;
	 *  7. `siblingKeepsBraces` — an if/else de-braces BOTH branches or NEITHER. The probe
	 *     answers through this function, so it inherits gate 4 instead of copying it, and
	 *     runs both ways: a bare branch opposite a brace-keeping sibling GAINS braces
	 *     through `wrapInBlock`, and a loop body, having no sibling, always arrives `false`;
	 *  8. a BARE `if` in then-position gains a synthesized brace block (`bracesRequiredInThen`): `if (a) if (b) … else …`
	 *     reads as a dangling-else puzzle; so does a BARE loop there before an `else` whose tail ends on an else-less `if`
	 *     (`tailDanglingIf`), or EVERY such loop under `loopGuard`. The parse tree has already bound that `else`, so
	 *     bracing cannot change semantics and this gate runs even under `suppress`.
	 */
	public static function unwrapStmt(
		body: Dynamic, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, elseFollows: Bool, hasTrailingSemi: Bool,
		siblingKeepsBraces: Bool, isIfThenBody: Bool
	): Dynamic {
		if ((!drop && !symmetry) || body == null) return body;
		if (!Reflect.isEnumValue(body)) return body;
		final block: EnumValue = cast body;
		// Gate 8, the repair direction: braces are REQUIRED here, so fmt self-heals a
		// previously unwrapped source.
		if (drop && bracesRequiredInThen(block, isIfThenBody, elseFollows, loopGuard)) return wrapInBlock(block, 'BlockStmt');
		// Gate 7's repair direction - see `needsSymmetryWrap`. This is the ONE direction
		// `symmetry` alone arms.
		if (needsSymmetryWrap(block, siblingKeepsBraces, isIfThenBody)) return wrapInBlock(block, 'BlockStmt');
		// `singleStatementBraces: "symmetric"` asks for the repair direction WITHOUT the
		// removal one, so everything below - the whole de-brace decision - is skipped.
		// Gate 8 above is skipped with it: it exists to repair a shape the REMOVE
		// direction can produce, and under symmetry-only nothing can.
		if (!drop) return body;
		// Gate 6. The hazard it guards: de-bracing `for (…) { x; };` would emit `for (…) x;;`,
		// which anyparse parses and the Haxe compiler rejects. The writer re-emits that `;`
		// (the body's own trail slot), so a body carrying one keeps its braces - a do-body too.
		if (hasTrailingSemi) return body;
		// The do-body is the ONE brace-droppable field a suppress frame cannot reach: its
		// rendering is always followed by the `while (...)` keyword+paren, so no de-braced
		// do-body can ever sit on the trailing spine of an enclosing then-body. Gate 5's
		// span-precision therefore lets it through unconditionally.
		if (Type.enumConstructor(block) == 'BlockBody') return unwrapDoBody(block);
		if (Type.enumConstructor(block) != 'BlockStmt') return body;
		// Gate 7 - if/else brace symmetry: when the SIBLING branch keeps its braces, this
		// branch keeps its own too. De-bracing one half of an if/else while the other stays
		// braced (`if (b) return true; else { ... }`) is an asymmetry violation, so fail closed.
		if (siblingKeepsBraces) return body;
		// The de-brace decision (gates 1-8) lives in `deBracedElem`, shared with
		// `hoistTrailingComment` so a same-line trailing comment on the single statement
		// travels with the bare statement (the writer folds it after the statement's own
		// `;`); every standalone-comment / dangling-else / symmetry gate still fails closed there.
		final elem: Null<Dynamic> = deBracedElem(
			body, drop, suppress, loopGuard, elseFollows, hasTrailingSemi, siblingKeepsBraces, isIfThenBody
		);
		return elem == null ? body : elem.node;
	}

	/**
	 * Would this branch RENDER with braces? True only when `body` is a
	 * brace-bearing `BlockStmt` that `unwrapStmt` would NOT de-brace. A branch
	 * that carries no braces to begin with - a bare statement, or an
	 * `else if` (`IfStmt`) - returns false: there is nothing to stay
	 * asymmetric against. The if/else splices call this to probe the OTHER
	 * branch, feeding gate 7 so `if (b) { one; } else { a; b; }` keeps both
	 * braced while `if (a) x(); else if (b) y(); else z();` still de-braces.
	 *
	 * It stays consistent with gate 7's repair direction WITHOUT recursing:
	 * the probe calls `unwrapStmt` with symmetry forced OFF, and the repair arm
	 * fires only when symmetry is ON - so a probe can never reach it (it also
	 * calls in only for a `BlockStmt`, which `innerSelfTerminates` excludes
	 * from the arm anyway). That is what keeps a chain from oscillating: no
	 * branch's answer depends on an answer that depends on it. The one wrap a
	 * probe MUST account for is gate 8's (then-position bare `if`), which is
	 * unconditional and handled by the `IfStmt` arm below.
	 */
	public static function keepsBraces(
		body: Dynamic, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, elseFollows: Bool, hasTrailingSemi: Bool,
		isIfThenBody: Bool
	): Bool {
		if (body == null || !Reflect.isEnumValue(body)) return false;
		// omega-brace-symmetry: under symmetry-only nothing is ever de-braced, so the
		// question collapses to the source shape - a block renders with its braces and
		// everything else renders bare. `drop == false, symmetry == false` is the
		// knob-off path and answers `false` for everything, as it always did.
		// omega-ssb-wrap: a bare `if` in then-position RENDERS braced (the wrap
		// direction synthesizes its block), so sibling-symmetry probes must see it
		// as brace-keeping.
		// `unwrapStmt` (symmetry forced off) returns the body UNCHANGED only when it would NOT
		// de-brace it on its own merits (gates 1-6, 8) - i.e. the block renders WITH its braces.
		// Gate 4's trailing-spine test is reached through that call, so this probe and the real
		// splice can never disagree about a dangling `else`.
		return if (!drop)
			symmetry && Type.enumConstructor(cast body) == 'BlockStmt'
		else if (bracesRequiredInThen(cast body, isIfThenBody, elseFollows, loopGuard))
			drop
		else
			Type.enumConstructor(cast body) == 'BlockStmt'
				&& unwrapStmt(body, drop, symmetry, suppress, loopGuard, elseFollows, hasTrailingSemi, false, isIfThenBody) == body;
	}

	/**
	 * ω-single-stmt-braces CHAIN symmetry: does ANY branch of an if / else-if /
	 * else chain keep its braces? OR of `keepsBraces` over the outer then, every
	 * else-if then, and the terminal else block, walking the nested `elseBody`
	 * spine from `ifStmt`, the chain root's own `HxIfStmt` struct. `IfStmt(stmt)` wraps a
	 * single `HxIfStmt` struct, reached via `Type.enumParameters(v)[0]`; its `thenBody` /
	 * `elseBody` are portable field accesses. When true the caller forces braces on EVERY branch (symmetric-
	 * braced); only a chain whose every branch is de-braceable de-braces them all.
	 * A null `elseBody` (a lone `if`) or a non-`if` terminal are handled by the
	 * walk. Each branch's `elseFollows` is derived from the spine so gate 4
	 * (dangling-else) matches its real splice exactly, and `hasTrailingSemi` is
	 * read from each body's own `TrailPresent` slot, the argument its real splice passes
	 * (gate 6) — missing it would leave that branch braced while earlier branches
	 * de-brace. Byte-inert when `drop` is off. `suppress` is THREADED into every
	 * `keepsBraces` probe rather than short-circuiting the scan: a suppressed frame
	 * holds braces on exactly the branches whose de-braced tail could capture the
	 * enclosing `else` (gate 5), and the immediate-pair probe at each splice already
	 * reads it that way - a scan that ignored it would answer `false` for a chain
	 * whose links visibly keep their braces, leaving the head branch bare while its
	 * siblings gained braces from the pair probe. That mixed state is the one thing
	 * the chain gate exists to prevent. Suppress can only ever ADD braces here: it
	 * is a keep-arm of `deBracedElem`, never a de-brace one.
	 */
	public static function chainForcesBraces(ifStmt: Dynamic, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool): Bool {
		if (!drop && !symmetry) return false;
		var stmt: Null<Dynamic> = ifStmt;
		while (stmt != null) {
			final elseBody: Dynamic = stmt.elseBody;
			if (keepsBraces(stmt.thenBody, drop, symmetry, suppress, loopGuard, elseBody != null, stmt.thenBodyTrailPresent == true, true))
				return true;
			final link: Null<Any> = elseIfLink(stmt, drop, suppress);
			if (link == null)
				return elseBody != null
					&& keepsBraces(elseBody, drop, symmetry, suppress, loopGuard, false, stmt.elseBodyTrailPresent == true, false);
			stmt = link;
		}
		return false;
	}

	/**
	 * Does the `if` chain at `ifStmt`, read branch by branch AS THE WRITER EMITS IT, hold a branch none of `bracedCtors`?
	 * Each branch goes through `unwrapStmt` with the chain's own brace verdict (`chainSuppress`, or `chainForcesBraces` at a
	 * root), so a `{ single; }` the writer de-braces is read as the statement it becomes and a de-braced `else { if … }` is
	 * the next link. The ladder of a glued `switch` branch asks it, so its verdict holds on the writer's first pass.
	 */
	public static function chainHasBareBranch(
		ifStmt: Any, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, chainSuppress: Bool, bracedCtors: Array<String>
	): Bool {
		final forced: Bool = chainSuppress || chainForcesBraces(ifStmt, drop, symmetry, suppress, loopGuard);
		var stmt: Null<Any> = ifStmt;
		while (stmt != null) {
			final elseBody: Null<Any> = elseBodyOf(stmt);
			final thenTrail: Bool = Reflect.field(stmt, 'thenBodyTrailPresent') == true;
			final thenBody: Null<Any> = unwrapStmt(
				Reflect.field(stmt, 'thenBody'), drop, symmetry, suppress, loopGuard, elseBody != null, thenTrail, forced, true
			);
			if (isBareOf(thenBody, bracedCtors)) return true;
			if (elseBody == null) return false;
			final elseTrail: Bool = Reflect.field(stmt, 'elseBodyTrailPresent') == true;
			final eff: Null<Any> = unwrapStmt(elseBody, drop, symmetry, suppress, loopGuard, false, elseTrail, forced, false);
			if (!Reflect.isEnumValue(eff) || Type.enumConstructor(cast eff) != 'IfStmt') return isBareOf(eff, bracedCtors);
			stmt = paramAt(cast eff, 0);
		}
		return false;
	}

	/**
	 * The same-line trailing comment (verbatim, delimiters intact) that must
	 * travel with the de-braced single statement, or `null` when `unwrapStmt`
	 * does not de-brace `body` to a plain inner statement OR the statement
	 * carries no trailing comment. The writer folds the returned comment in
	 * after the bare statement's own `;` (`foldTrailingIntoBodyGroup`). Same
	 * gate arguments as `unwrapStmt` so the two stay in lock-step.
	 */
	public static function hoistTrailingComment(
		body: Dynamic, drop: Bool, suppress: Bool, loopGuard: Bool, elseFollows: Bool, hasTrailingSemi: Bool, siblingKeepsBraces: Bool,
		isIfThenBody: Bool
	): Null<String> {
		final elem: Null<Dynamic> = deBracedElem(
			body, drop, suppress, loopGuard, elseFollows, hasTrailingSemi, siblingKeepsBraces, isIfThenBody
		);
		if (elem == null) return null;
		final own: Null<String> = elem.trailingComment;
		return own ?? openTrailingOf(body);
	}

	/**
	 * `value` inside a synthesized single-element block of ITS OWN enum — `blockCtor` names the block
	 * constructor there, and `lift` raises the value into the block's element type when the two differ.
	 *
	 * One constructor for both symmetry directions. The STATEMENT side (gates 7 and 8) wraps a statement
	 * into a block of statements: same enum, no lift. The VALUE side wraps a branch EXPRESSION into a
	 * block expression, whose elements are STATEMENTS — so it passes a lift that builds the
	 * expression-statement, typed, from the writer's generated code. What is shared is the part that
	 * would otherwise drift: the Star element wrapper and the block ctor's positional slot vector.
	 * The element's `sepAfter` — the block writer writes back the `;` it records — is set only when an
	 * unlifted statement does not terminate itself; a lifted one owns its terminator through the lift, which
	 * asks the grammar whether the expression needs one, so a synthesized block never gains a `;` after a `}`.
	 */
	public static function wrapInBlock(value: EnumValue, blockCtor: String, ?lift: (EnumValue) -> Dynamic): Dynamic {
		final en: Null<Enum<Dynamic>> = Type.getEnum(cast value);
		if (en == null) return value;
		final raise: Null<(EnumValue) -> Dynamic> = lift;
		final elem: Dynamic = {
			blankBefore: false,
			blankAfterLeadingComments: false,
			newlineBefore: true,
			leadingComments: [],
			trailingComment: null,
			trailingBeforeSep: false,
			sepAfter: raise == null && !(innerSelfTerminates(value) && spineTerminated(value)),
			node: raise == null ? value : raise(value)
		};
		final args: Array<Dynamic> = [[elem], null, null, false, [], false];
		return Type.createEnum(en, blockCtor, args);
	}

	/**
	 * The one answer to "did the writer wrap this bare body in braces?": true when `eff` is a block
	 * `wrapInBlock` synthesized around `raw`. Its single element IS `raw`, or the statement a lift raised it
	 * into, which no parsed block can satisfy, and a de-braced or untouched body is never a block holding itself.
	 */
	public static function wrappedFrom(eff: Null<Any>, raw: Null<Any>): Bool {
		if (eff == null || raw == null || eff == raw || !Reflect.isEnumValue(eff)) return false;
		final stmts: Null<Any> = paramAt(cast eff, 0);
		if (!(stmts is Array)) return false;
		final elems: Array<Any> = cast stmts;
		if (elems.length != 1) return false;
		final node: Any = triviaNode(elems[0]);
		return node == raw || (Reflect.isEnumValue(node) && paramAt(cast node, 0) == raw);
	}

	/**
	 * `eff` with the head-gap comments moved inside it when it is the block wrapped around `raw`: the
	 * same-line one (`if (c) // n`) becomes the block's open-brace comment and the own-line run leads its
	 * element. Those comments lead the bare body, so once the body gains braces they belong inside them;
	 * written before the `{` they push the brace onto a line of its own. The block is the writer's own,
	 * so it is safe to fill.
	 */
	public static function adoptHeadGapComments(
		eff: Null<Any>, raw: Null<Any>, sameLine: Null<String>, ownLines: Null<Array<String>>
	): Null<Any> {
		final hasOwnLines: Bool = ownLines != null && ownLines.length > 0;
		if ((sameLine == null && !hasOwnLines) || !wrappedFrom(eff, raw)) return eff;
		final block: EnumValue = cast eff;
		final ps: Array<Any> = Type.enumParameters(block);
		final elems: Array<Any> = cast ps[0];
		if (ownLines != null && hasOwnLines) Reflect.setField(elems[0], 'leadingComments', ownLines.copy());
		if (sameLine == null || ps.length < OPEN_TRAILING_ARITY) return eff;
		ps[OPEN_TRAILING_INDEX] = sameLine;
		return Type.createEnum(Type.getEnum(block), Type.enumConstructor(block), ps);
	}

	/** The own-line head-gap `comments` still written outside the body: none once `adoptHeadGapComments` moved them inside. */
	public static function commentsOutsideWrap(comments: Array<String>, eff: Null<Any>, raw: Null<Any>): Array<String> {
		return comments.length == 0 || !wrappedFrom(eff, raw) ? comments : [];
	}

	/** The same-line head-gap `comment` still written outside the body: none once `adoptHeadGapComments` moved it inside. */
	public static function sameLineOutsideWrap(comment: Null<String>, eff: Null<Any>, raw: Null<Any>): Null<String> {
		return comment == null || !wrappedFrom(eff, raw) ? comment : null;
	}

	/**
	 * omega-value-brace-symmetry: does a VALUE-position branch need a synthesized block so its `if` /
	 * `else` pair is braced on both sides or neither?
	 *
	 * The value twin of gate 7's question, asked differently because the two sides differ in what
	 * "braced" means. A statement body may be DE-braced, so gate 7 has to probe what its sibling would
	 * RENDER as (`keepsBraces`); a value branch is never de-braced, so being braced is simply being
	 * `blockCtor`. Sharing one predicate would mean one function answering two questions.
	 *
	 * `skipCtors` carries the shapes a wrap would break: the chain ctor (`else if`, where a block would
	 * bury the chain) and any brace-LED value such as an object literal, which a block would re-open in
	 * statement position where `{` reads as a block.
	 */
	public static function symmetryNeedsValueWrap(
		value: Dynamic, sibling: Dynamic, armed: Bool, blockCtor: String, skipCtors: Array<String>
	): Bool {
		if (!armed || value == null || sibling == null) return false;
		if (!Reflect.isEnumValue(value) || !Reflect.isEnumValue(sibling)) return false;
		if (Type.enumConstructor(cast sibling) != blockCtor) return false;
		final own: String = Type.enumConstructor(cast value);
		return own != blockCtor && !skipCtors.contains(own) && !isSplice(value);
	}

	/**
	 * omega-try-brace-symmetry: the group verdict for ONE try/catch construct — `0` leave every body
	 * as it stands, `1` brace every body, `2` de-brace every body.
	 *
	 * The try/catch twin of gate 7, asked over a group whose members live in two different fields: the
	 * try body, and the body of every `catch` clause. `chainForcesBraces` answers the same question for
	 * an if/else-if chain and this is the same shape — one verdict for the whole construct, so no
	 * member can end up braced opposite a bare sibling. A group de-braces only when EVERY member can;
	 * a single member that cannot pulls the whole construct to `1` as soon as anything is braced.
	 *
	 * `deBraceable` is a MACRO-time discriminator, false for the value-position forms
	 * (`HxTryCatchExpr`, `HxTryCatchStmtBare`): a value branch is never de-braced, exactly as
	 * `valueBraceSymmetry` leaves the value-`if` wrap-only. `blockCtor` names what "braced" means for
	 * the form — `BlockStmt` for the statement one, `BlockExpr` for the value ones.
	 *
	 * De-brace is POSITION-sensitive, and that is not a nicety: Haxe rejects a `;` in front of `catch`
	 * (`try f(); catch (e) g();` is `Expected }`, verified against the compiler), so every body but the
	 * last must render with no terminator of its own. `tryDeBraced` takes that as `keepTrail` and
	 * refuses whatever it cannot strip.
	 */
	public static function tryBraceVerdict(
		body: Dynamic, catches: Null<Array<Dynamic>>, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, blockCtor: String,
		deBraceable: Bool
	): Int {
		final bodies: Array<Dynamic> = tryGroupBodies(body, catches);
		// A bare spliced body is neither braced nor bare, so the group has no verdict to repair toward.
		if ((!drop && !symmetry) || bodies.exists(isSplice)) return 0;
		var anyBraced: Bool = false;
		var allDeBrace: Bool = deBraceable;
		for (i => b in bodies) {
			final last: Bool = i == bodies.length - 1;
			final braced: Bool = b != null && Reflect.isEnumValue(b) && Type.enumConstructor(cast b) == blockCtor;
			if (braced) anyBraced = true;
			// A body that carries no braces is ALREADY in the de-braced state, so it does not block the
			// group - asking "is every body braced" instead would send `try { f(); } catch (e) g();`
			// through a wrap that the very next pass undoes, and `fmt` would need two rewrites to
			// settle what one can decide.
			if (allDeBrace && (braced ? tryDeBraced(b, last, suppress) == null : !bareLegalAt(b, last))) allDeBrace = false;
		}
		// The text must read back as the statement it was written for; see `staysStatementTry`.
		if (allDeBrace && !staysStatementTry(bodies[bodies.length - 1], drop, symmetry, suppress, loopGuard)) allDeBrace = false;
		// Gate 6 for the group: the writer keeps a `;` written after the last catch body, and
		// `catch (e) x;;` does not compile, so that `;` keeps the group braced.
		if (allDeBrace && catches != null && catches.length > 0 && catchCarriesSemi(catches[catches.length - 1])) allDeBrace = false;
		// omega-brace-symmetry: verdict 2 IS the de-brace direction, so symmetry-only
		// can never reach it - a group with a braced member is repaired upward (1) and
		// one with none is left alone (0).
		return if (drop && allDeBrace) 2 else if (anyBraced) 1 else 0;
	}

	/**
	 * The try body under the group verdict. Spliced around `HxTryCatchStmt.body` /
	 * `HxTryCatchExpr.body` / `HxTryCatchStmtBare.body` by `@:fmt(tryBraceSymmetry(...))`, ahead of any
	 * layout dispatch, so everything downstream lays out the substituted shape.
	 *
	 * The try body is a `;`-forbidden position whenever a `catch` follows it, which the grammar makes
	 * all but certain — `keepTrail` is true only for the degenerate catch-less parse.
	 */
	public static function trySymmetryBody(
		body: Dynamic, catches: Null<Array<Dynamic>>, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, blockCtor: String,
		deBraceable: Bool, ?lift: (EnumValue) -> Dynamic
	): Dynamic {
		final last: Bool = catches == null || catches.length == 0;
		return trySubstBody(
			body, tryBraceVerdict(body, catches, drop, symmetry, suppress, loopGuard, blockCtor, deBraceable), blockCtor, last, suppress,
			lift
		);
	}

	/**
	 * Every catch clause under the same group verdict — a NEW array of copied elements when a body
	 * actually changes, and the ORIGINAL array otherwise, so a construct the verdict does not move
	 * stays allocation-inert as well as byte-inert.
	 *
	 * Only the LAST clause keeps its statement terminator: it doubles as the terminator of the whole
	 * try/catch statement, while every earlier one renders without, because Haxe rejects a `;` in front
	 * of the next `catch`. The clause node is reached through `triviaNode` — Star elements arrive as
	 * `Trivial` wrappers, a plain Ref does not — and both levels are copied so the parsed tree is never
	 * mutated under the writer.
	 */
	public static function trySymmetryCatches(
		catches: Null<Array<Dynamic>>, body: Dynamic, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool, blockCtor: String,
		deBraceable: Bool, ?lift: (EnumValue) -> Dynamic, ?sameLineSlot: String, ?ownLinesSlot: String
	): Dynamic {
		if (catches == null || catches.length == 0) return catches;
		final verdict: Int = tryBraceVerdict(body, catches, drop, symmetry, suppress, loopGuard, blockCtor, deBraceable);
		if (verdict == 0) return catches;
		var changed: Bool = false;
		final out: Array<Dynamic> = [];
		for (i => c in catches) {
			final wrapped: Bool = hasStructField(c, 'node');
			final node: Dynamic = wrapped ? Reflect.field(c, 'node') : c;
			final cur: Dynamic = hasStructField(node, 'body') ? Reflect.field(node, 'body') : null;
			final next: Dynamic = trySubstBody(cur, verdict, blockCtor, i == catches.length - 1, suppress, lift);
			if (next == cur) {
				out.push(c);
				continue;
			}
			changed = true;
			final nodeCopy: Dynamic = Reflect.copy(node);
			Reflect.setField(nodeCopy, 'body', adoptClauseHeadGap(nodeCopy, next, cur, sameLineSlot, ownLinesSlot));
			if (!wrapped) {
				out.push(nodeCopy);
				continue;
			}
			final elemCopy: Dynamic = Reflect.copy(c);
			Reflect.setField(elemCopy, 'node', nodeCopy);
			out.push(elemCopy);
		}
		return changed ? out : catches;
	}

	/**
	 * Gate 7's repair direction (omega-ssb-symmetry-wrap): should this body gain the
	 * braces its brace-keeping sibling has? Runs under `suppress` for the same reason
	 * the gate-8 wrap does - adding braces never changes semantics. The skip list is the
	 * ELSE-position exemption: `else if` / `else switch` glue to the `else` line, while the
	 * same ctor in then-position (`if (a) switch k {…} else {…}`) has no keyword to glue to,
	 * so it is wrapped like any other bare then-body. `innerSelfTerminates` is gate 3 read in
	 * reverse and carries TWO exclusions: a statement with no terminator of its own (`else r()`
	 * with no `;`) would not re-parse inside braces, and a brace-bearing `BlockStmt` /
	 * `BlockBody` is already braced - wrapping it again would nest a redundant level.
	 */
	private static inline function needsSymmetryWrap(block: EnumValue, siblingKeepsBraces: Bool, isIfThenBody: Bool): Bool {
		return siblingKeepsBraces
			&& (isIfThenBody || !SYMMETRY_WRAP_SKIP_CTORS.contains(Type.enumConstructor(block)))
			&& innerSelfTerminates(block)
			&& !isSplice(block);
	}

	/** Is `o` a trivia typedef struct that declares `name`? Enum values and `null` are not. */
	private static inline function hasStructField(o: Dynamic, name: String): Bool {
		return o != null && !Reflect.isEnumValue(o) && Reflect.hasField(o, name);
	}

	/** The `i`-th enum parameter, or `null` when the ctor carries fewer. */
	private static inline function paramAt(e: EnumValue, i: Int): Dynamic {
		final ps: Array<Dynamic> = Type.enumParameters(e);
		return i < ps.length ? ps[i] : null;
	}

	/**
	 * The payload of an `anyparse.runtime.Trivial` element wrapper, or the value
	 * itself when it is not wrapped. Star-field elements arrive wrapped; a plain
	 * Ref field does not, and no grammar typedef declares a field named `node`.
	 */
	private static inline function triviaNode(v: Dynamic): Dynamic {
		return hasStructField(v, 'node') ? Reflect.field(v, 'node') : v;
	}

	/** An `HxIfStmt` struct's else body, null for a lone `if`. */
	private static inline function elseBodyOf(ifStmt: Any): Any {
		return Reflect.field(ifStmt, 'elseBody');
	}

	/**
	 * Whether gate 8 requires braces around the then-position statement `v`: a bare `if` always, a bare
	 * loop when an `else` follows it and the bare form could capture that `else` on reparse (`tailDanglingIf`),
	 * or whenever `loopGuard` asks for the cautious form.
	 */
	private static function bracesRequiredInThen(v: EnumValue, isIfThenBody: Bool, elseFollows: Bool, loopGuard: Bool): Bool {
		if (!isIfThenBody) return false;
		final ctor: String = Type.enumConstructor(v);
		return ctor == 'IfStmt' || (elseFollows && ELSE_GUARDED_LOOP_CTORS.contains(ctor) && (loopGuard || tailDanglingIf(v)));
	}

	/**
	 * Whether the `if` / loop `v` ends on a terminator of its own, read down its trailing spine: in
	 * `if (a) for (x in xs) g(x) else h();` the `else` closes the loop's `g(x)`, so a brace block built
	 * around the loop must write that `;` itself. Kinds the walk does not model answer `true`.
	 */
	private static function spineTerminated(v: Null<Any>): Bool {
		if (v == null || !Reflect.isEnumValue(v)) return true;
		final e: EnumValue = cast v;
		final ctor: String = Type.enumConstructor(e);
		final head: Null<Any> = paramAt(e, 0);
		final elseBody: Null<Any> = ctor == 'IfStmt' ? elseBodyOf(head) : null;
		// An else body's own `;` is its statement's: the slot's `@:trailOpt(';')` sees only a second one.
		if (elseBody != null) return spineTerminated(elseBody);
		// A then or loop body before the `else` may leave its terminator to its slot's `@:trailOpt(';')`.
		final tail: Null<String> = if (ctor == 'IfStmt')
			'thenBody'
		else if (ELSE_GUARDED_LOOP_CTORS.contains(ctor))
			'body'
		else
			null;
		// Off the spine, only the statements that may leave their `;` to what follows can lack it.
		return tail == null
			? innerSelfTerminates(e) || !STATEMENT_TRY_TAIL_CTORS.contains(ctor)
			: !hasStructField(head, tail)
				|| Reflect.field(head, '${tail}TrailPresent') == true
				|| spineTerminated(Reflect.field(head, tail));
	}

	/**
	 * The catch-clause twin of `adoptHeadGapComments`: a clause body the group verdict braced takes the clause's head-gap
	 * comments (`sameLineSlot`, cuddled to the `)`; `ownLinesSlot`, the run below it) inside its new braces, and the
	 * clause COPY loses them, so its separator writes nothing outside. A body that was not wrapped is returned as is.
	 */
	private static function adoptClauseHeadGap(
		clause: Any, wrapped: Null<Any>, raw: Null<Any>, sameLineSlot: Null<String>, ownLinesSlot: Null<String>
	): Null<Any> {
		if (!wrappedFrom(wrapped, raw)) return wrapped;
		final sameLine: Null<String> = sameLineSlot == null ? null : Reflect.field(clause, sameLineSlot);
		final ownLines: Null<Array<String>> = ownLinesSlot == null ? null : Reflect.field(clause, ownLinesSlot);
		if (sameLineSlot != null) Reflect.setField(clause, sameLineSlot, null);
		if (ownLinesSlot != null) Reflect.setField(clause, ownLinesSlot, []);
		return adoptHeadGapComments(wrapped, raw, sameLine, ownLines);
	}

	/**
	 * Does this statement carry its own terminator when it stands alone outside a
	 * block? Gate 3 asks it about HOISTING a statement OUT of braces; the gate-7
	 * repair arm asks the reverse question (may this statement be put INSIDE braces).
	 * The two differ only on inputs that are already invalid Haxe - e.g. a
	 * `WhileStmt` whose own body is a bare unterminated statement answers `true`
	 * here, but both that input and its wrapped form are rejected by the compiler, so
	 * no valid program is affected.
	 */
	private static function innerSelfTerminates(inner: EnumValue): Bool {
		return switch Type.enumConstructor(inner) {
			case 'ReturnStmt', 'ExprStmt': Type.enumParameters(inner)[1] == true;
			case 'VoidReturnStmt', 'ThrowStmt', 'BreakStmt', 'ContinueStmt', 'DoWhileStmt', 'IfStmt', 'WhileStmt', 'ForStmt', 'SwitchStmt',
				'SwitchStmtBare', 'TryCatchStmt', 'TryCatchStmtBare':
				true;
			// Brace-bearing already - it self-terminates on `}`, but neither caller wants it:
			// gate 3 would unwrap `{ { x; } }` one level (that is `unnecessary-block`'s job) and
			// the gate-7 repair arm would wrap an ALREADY braced branch a second time. This arm
			// is the only thing keeping either from happening, so do not move it to the `true`
			// side without giving both callers their own guard.
			case 'BlockStmt', 'BlockBody': false;
			case _: false;
		};
	}

	/**
	 * Gates 4 and 5: would a bare `else` written directly after `v`'s rendering
	 * (modulo the statement's own trailing `;` and trivia) bind INSIDE `v`
	 * instead of to the `if` that owns it?
	 *
	 * The walk follows the TRAILING SPINE - at each node, only the child whose
	 * rendering ends the node's own rendering. Everything else is unreachable by
	 * a following `else`, so `f(x -> if (c) y)` is safe (the call's `)` seals the
	 * arrow body) while `x = () -> if (c) y` is not (nothing follows the arrow
	 * body). An `if` on the spine is dangerous only when it has NO `else` of its
	 * own; when it has one, that `else` is already taken and the walk continues
	 * into its branch, which is what makes `while (c) if (b) p(); else q();`
	 * safe in front of an outer `else` (verified against the Haxe compiler).
	 *
	 * Three-way classification, all of it fail-closed:
	 *  - `Cond*` (raw conditional-compilation regions) are opaque - the `#end`
	 *    marker is not a token the parser sees, so anything can be at the tail:
	 *    dangerous whenever reached.
	 *  - `tailSealed` ctors end on `)` / `]` / `}` / an operator / an identifier,
	 *    so nothing inside them can reach the `else`: safe without recursing.
	 *  - `tailOperandIndex` ctors end on one designated child: recurse into it.
	 * Any ctor in NONE of those falls back to `containsIf`, the whole-subtree
	 * over-approximation this gate used before the spine walk existed - an
	 * unmodelled shape can only over-KEEP braces, never over-remove them.
	 *
	 * MAINTENANCE: adding a grammar ctor needs an entry here only to gain
	 * precision. A WRONG entry is the one hazard - a ctor listed as sealed that
	 * actually ends on a child, or a tail index pointing at a child that is not
	 * rendered last, silently drops a brace pair that carries meaning.
	 */
	private static function tailDanglingIf(v: Dynamic): Bool {
		if (v == null) return false;
		if (!Reflect.isEnumValue(v)) return containsIf(v);
		final e: EnumValue = cast v;
		final ctor: String = Type.enumConstructor(e);
		if (ctor.startsWith('Cond')) return true;
		if (tailSealed(ctor)) return false;
		final operand: Int = tailOperandIndex(ctor);
		if (operand >= 0) return tailDanglingIf(paramAt(e, operand));
		final head: Dynamic = paramAt(e, 0);
		return switch ctor {
			case 'IfStmt': elseTailDanglingIf(head, 'elseBody');
			case 'IfExpr': elseTailDanglingIf(head, 'elseBranch');
			// Loop / lambda / function typedefs whose LAST field is the body.
			case 'WhileStmt', 'WhileExpr', 'ForStmt', 'ForExpr', 'ForReifExpr', 'ThinParenLambdaExpr', 'ParenLambdaExpr', 'FnExpr',
				'NamedFnExpr', 'LocalFnStmt', 'LocalInlineFnStmt':
				fieldTailDanglingIf(head, 'body');
			case 'TryCatchStmt', 'TryCatchStmtBare', 'TryExpr': tailCatchDanglingIf(head);
			case 'MetaExpr': fieldTailDanglingIf(head, 'expr');
			case 'MetaStmt': fieldTailDanglingIf(head, 'stmt');
			case _: containsIf(e);
		};
	}

	/**
	 * The `if` / `if`-expression arm of `tailDanglingIf`: an else-less `if` at the
	 * tail captures the following `else`, so it is dangerous whatever its then-body
	 * looks like (a braced then-body seals nothing - the `if` itself is still open).
	 * With an `else` present that `else` is already bound, and the spine continues
	 * into its branch, so an `else if` chain is decided by its FINAL arm.
	 */
	private static function elseTailDanglingIf(head: Dynamic, elseField: String): Bool {
		if (!hasStructField(head, elseField)) return true;
		final elseBody: Dynamic = Reflect.field(head, elseField);
		return elseBody == null || tailDanglingIf(elseBody);
	}

	/**
	 * The try/catch arm: the rendering ends on the LAST catch clause's body, or on
	 * the try body when there are no catches. Covers the block-bodied `TryCatchStmt`
	 * too, whose last catch body may itself be bare.
	 */
	private static function tailCatchDanglingIf(head: Dynamic): Bool {
		if (!hasStructField(head, 'catches')) return true;
		final catches: Null<Array<Dynamic>> = Reflect.field(head, 'catches');
		return catches == null || catches.length == 0
			? fieldTailDanglingIf(head, 'body')
			: fieldTailDanglingIf(triviaNode(catches[catches.length - 1]), 'body');
	}

	/**
	 * The trailing spine through a NAMED field of a trivia typedef struct. A field the
	 * struct does not declare at all answers DANGEROUS: that is what a grammar rename
	 * looks like from a name-keyed walk, and reading it as "absent, therefore nothing
	 * is rendered, therefore safe" would silently start dropping braces the walk can no
	 * longer reason about. A DECLARED field holding `null` stays safe - an omitted
	 * `@:optional` body (a body-less `catch (e:T)`, a signature-only `function()`)
	 * renders nothing after the token that precedes it.
	 */
	private static function fieldTailDanglingIf(head: Dynamic, name: String): Bool {
		return !hasStructField(head, name) || tailDanglingIf(Reflect.field(head, name));
	}

	/**
	 * Ctors whose rendering ends on a token no `else` can attach to: a closing
	 * `)` / `]` / `}`, a postfix operator, or an identifier. Nothing inside them
	 * is on the trailing spine, so `tailDanglingIf` stops without recursing.
	 * `BlockBody` / `ExprBody` are shared ctor names across `HxDoWhileBody`,
	 * `HxFnBody` and `HxFnExprBody`; all three `BlockBody` variants are
	 * brace-bearing and all three `ExprBody` variants are single-operand, so the
	 * name-keyed classification is unambiguous for both.
	 */
	private static function tailSealed(ctor: String): Bool {
		return switch ctor {
			// Statements closed by `}` (block / switch / untyped block).
			case 'BlockStmt', 'SwitchStmt', 'SwitchStmtBare', 'UntypedBlockStmt': true;
			// Keyword statements closed by their own `;` or by the do-while `)`.
			case 'DoWhileStmt', 'BreakStmt', 'ContinueStmt', 'VoidReturnStmt', 'EmptyStmt', 'EllipsisStmt', 'ErrorStmt': true;
			// Function / do-while body wrappers that carry their own braces or `;`.
			case 'BlockBody', 'UntypedBlockBody', 'NoBody': true;
			// Expressions closed by a brace or a paren.
			case 'ArrayExpr', 'ObjectLit', 'BlockExpr', 'ParenExpr', 'ECheckTypeExpr', 'NewExpr', 'TypedCastExpr', 'SwitchExpr',
				'SwitchExprBare', 'DollarBlockExpr', 'DollarReifExpr', 'DoWhileExpr':
				true;
			// Postfix operators and member access - the last token is a bracket, an
			// operator or a name.
			case 'IndexAccess', 'Call', 'FieldAccess', 'SafeFieldAccess', 'ForceFieldAccess', 'PostIncr', 'PostDecr': true;
			case _: false;
		};
	}

	/**
	 * The positional child that ends this ctor's rendering, or `-1` when the ctor
	 * is not modelled that way (sealed, struct-shaped, or unknown). Trivia
	 * synthesis APPENDS its slots after the grammar parameters - verified against
	 * the live parser (`Add` is `[left, right, Bool, null, null]`,
	 * `Ternary` is `[cond, then, else]`, `ExprStmt` is `[expr, Bool]`) - so the
	 * grammar-order indices below are stable in trivia mode.
	 */
	private static function tailOperandIndex(ctor: String): Int {
		return switch ctor {
			case 'Ternary': 2;
			// Every binary infix operator, incl. the arrows: the right operand is last.
			// `Is` / `HxType.Arrow` put a type there, which the walk treats conservatively.
			case 'Mul', 'Div', 'Mod', 'Add', 'Sub', 'Shl', 'UShr', 'Shr', 'BitOr', 'BitAnd', 'BitXor', 'Eq', 'NotEq', 'LtEq', 'GtEq', 'Lt',
				'Gt', 'Interval', 'Is', 'And', 'Or', 'NullCoal', 'In', 'Assign', 'AddAssign', 'SubAssign', 'MulAssign', 'DivAssign',
				'ModAssign', 'ShlAssign', 'UShrAssign', 'ShrAssign', 'BitOrAssign', 'BitAndAssign', 'BitXorAssign', 'NullCoalAssign',
				'BoolAndAssign', 'BoolOrAssign', 'ThinArrow', 'Arrow':
				1;
			// Single-operand statements, prefix operators and keyword-atom expressions.
			case 'ReturnStmt', 'ExprStmt', 'ThrowStmt', 'ExprBody', 'ReturnExpr', 'ThrowExpr', 'UntypedExpr', 'CastExpr', 'InlineExpr',
				'MacroExpr', 'Neg', 'Not', 'BitNot', 'PreIncr', 'PreDecr', 'Spread':
				0;
			case _: -1;
		};
	}

	private static function containsIf(v: Dynamic): Bool {
		if (v == null) return false;
		if (v is String || v is Bool || v is Float || v is Int) return false;
		if (Reflect.isEnumValue(v)) {
			final e: EnumValue = cast v;
			final ctor: String = Type.enumConstructor(e);
			return ctor == 'IfStmt' || ctor == 'IfExpr' || ctor.startsWith('Cond') || Type.enumParameters(e).exists(containsIf);
		}
		if (!(v is Array)) return Reflect.isObject(v) && Reflect.fields(v).exists(f -> containsIf(Reflect.field(v, f)));
		final arr: Array<Dynamic> = v;
		return arr.exists(containsIf);
	}

	/**
	 * Gates 1-2: the trivia `BlockStmt` param list must hold exactly one
	 * element and no comment in any brace-owned slot (block `openTrailing`
	 * / `closeTrailing` / `trailingLeading`, element `leadingComments`).
	 * Returns the single inner ELEMENT (the `Trivial` wrapper) when every
	 * gate passes, `null` otherwise. `allowTrailingComment` relaxes the
	 * element `trailingComment` gate: a same-line trailing comment on the
	 * single statement is permitted (it travels with the de-braced
	 * statement, hoisted by `hoistTrailingComment`), while every OTHER
	 * comment slot still fails closed.
	 */
	private static function singleCleanElem(ps: Array<Dynamic>, allowTrailingComment: Bool): Null<Dynamic> {
		if (ps.length < 6) return null; // plain-mode arity - not supported
		final stmts: Null<Array<Dynamic>> = ps[0];
		if (stmts == null || stmts.length != 1) return null;
		if (ps[1] != null) return null; // closeTrailing comment before `}`
		final trailingLeading: Null<Array<Dynamic>> = ps[4];
		if (trailingLeading != null && trailingLeading.length > 0) return null; // own-line comments before `}`
		if (ps[5] == true) return null; // stray trailing `;` owned by the Star
		final elem: Dynamic = stmts[0];
		if (elem == null) return null;
		final leading: Null<Array<Dynamic>> = elem.leadingComments;
		// openTrailing (a comment on the `{` line) travels with the statement the same way a
		// same-line trailing comment does — but only into an EMPTY trailing slot: the fold
		// site is one slot, so two comments cannot both land there.
		return if (leading != null && leading.length > 0)
			null
		else if (!allowTrailingComment && elem.trailingComment != null)
			null
		else if (ps[2] != null && !(allowTrailingComment && elem.trailingComment == null))
			null
		else
			elem;
	}

	/**
	 * Strict single-inner-statement gate (no trailing comment) returning the
	 * inner statement node - the do-body path, which has no channel to hoist
	 * a comment and so keeps its braces when one is present.
	 */
	private static function singleCleanInner(ps: Array<Dynamic>): Null<Dynamic> {
		final elem: Null<Dynamic> = singleCleanElem(ps, false);
		if (elem == null) return null;
		final inner: Dynamic = elem.node;
		return inner == null || !Reflect.isEnumValue(inner) ? null : inner;
	}

	/**
	 * Do-while body unwrap — `HxDoWhileBody.BlockBody` → `ExprBody`
	 * ctor mapping (`do { x(); } while (c);` → `do x() while (c);`).
	 * Only an `ExprStmt` inner maps (the other statement kinds have no
	 * `HxDoWhileBody` counterpart — braces kept). The mapped `ExprBody`
	 * carries `trailPresent=false`: modern Haxe REJECTS a `;` between a
	 * bare do-body and `while` (`do x(); while (c);` fails with
	 * "Expected while"), so the braceless canonical form drops it — the
	 * `while` keyword itself seals the statement boundary. The trivia
	 * `BlockBody` slot layout is identical to `BlockStmt`, so
	 * `singleCleanInner` is shared; dangling-else cannot arise (the body
	 * is always followed by `while`).
	 */
	private static function unwrapDoBody(block: EnumValue): Dynamic {
		final inner: Null<Dynamic> = singleCleanInner(Type.enumParameters(block));
		if (inner == null) return block;
		final innerE: EnumValue = cast inner;
		if (Type.enumConstructor(innerE) != 'ExprStmt') return block;
		final en: Null<Enum<Dynamic>> = Type.getEnum(cast block);
		return en == null ? block : Type.createEnum(en, 'ExprBody', [Type.enumParameters(innerE)[0], false]);
	}

	/**
	 * The single inner ELEMENT (`Trivial` wrapper) IFF `unwrapStmt` de-braces
	 * `body` to a plain inner statement - the ONLY case where a same-line
	 * trailing comment must be hoisted onto the de-braced statement. Every
	 * keep / wrap / do-body / non-BlockStmt case returns `null`. Shared by
	 * `unwrapStmt` (reads `.node`) and `hoistTrailingComment` (reads
	 * `.trailingComment`) so the two never disagree on whether de-bracing happened.
	 * The block's `openTrailing` comment — the one written on the `{` line
	 * (`} else { // Call error handlers`) — or null when the slot is empty.
	 *
	 * Only ever read AFTER `deBracedElem` returned an element, i.e. after
	 * `singleCleanElem` already accepted this slot, so the shape is known to be a
	 * `BlockStmt` in trivia mode. The slot index is the one `singleCleanElem`
	 * documents; keeping the read here rather than threading a second return value
	 * out of `deBracedElem` keeps every other caller's signature untouched.
	 */
	private static function openTrailingOf(body: Dynamic): Null<String> {
		if (body == null || !Reflect.isEnumValue(body)) return null;
		final ps: Array<Dynamic> = Type.enumParameters(cast body);
		return ps.length < OPEN_TRAILING_ARITY ? null : ps[OPEN_TRAILING_INDEX];
	}

	private static function deBracedElem(
		body: Dynamic, drop: Bool, suppress: Bool, loopGuard: Bool, elseFollows: Bool, hasTrailingSemi: Bool, siblingKeepsBraces: Bool,
		isIfThenBody: Bool
	): Null<Dynamic> {
		if (!drop || body == null || !Reflect.isEnumValue(body)) return null;
		final block: EnumValue = cast body;
		if (bracesRequiredInThen(block, isIfThenBody, elseFollows, loopGuard)) return null; // gate 8 wrap - no de-brace
		if (needsSymmetryWrap(block, siblingKeepsBraces, isIfThenBody)) return null; // gate 7 wrap - no de-brace
		if (Type.enumConstructor(block) != 'BlockStmt') return null; // do-body / non-block - no plain de-brace
		if (siblingKeepsBraces) return null; // gate 7 keep
		if (hasTrailingSemi) return null; // gate 6 keep
		final elem: Null<Dynamic> = singleCleanElem(Type.enumParameters(block), true);
		if (elem == null) return null; // gates 1-2
		final inner: Dynamic = elem.node;
		// Gates 4 + 5 share ONE test. `elseFollows` means an `else` is written directly
		// after this body; `suppress` means one is written after the enclosing then-body,
		// with this candidate's position inside it over-approximated to "on the spine".
		// Either way the question is the same: would that `else` bind inside the de-braced
		// statement instead of to its own `if`?
		return if (inner == null || !Reflect.isEnumValue(inner))
			null
		else if (bracesRequiredInThen(cast inner, isIfThenBody, elseFollows, loopGuard))
			null // gate 8 keep
		else if (!innerSelfTerminates(cast inner) || isSplice(inner))
			null // gate 3 terminator
		else if ((elseFollows || suppress) && tailDanglingIf(inner))
			null
		else
			elem;
	}

	/**
	 * `block` with its braces removed, or `null` when it may not lose them. Gates 1-3 are reached
	 * through `singleCleanElem` and `innerSelfTerminates`, so the comment / multi-statement /
	 * declaration refusals are shared verbatim with the if/else side.
	 *
	 * `keepTrail` is false in every position a `catch` follows, where the statement's own `;` would be
	 * a syntax error. Only the plain `@:trailOpt(';')` slot of an `ExprStmt` can be cleared there, so
	 * every other kind is refused: `ThrowStmt` / `VoidReturnStmt` carry a MANDATORY `@:trail(';')`, and
	 * `ReturnStmt`'s is decided at write time by `optionalSemicolon` — none of the three can promise a
	 * terminator-free rendering. An `if`/loop statement is refused for the same reason one level down:
	 * its own tail may end on a `;` this slot cannot reach (`try if (a) b(); catch …` does not compile).
	 */
	private static function tryDeBraced(block: Dynamic, keepTrail: Bool, suppress: Bool): Null<Dynamic> {
		if (block == null || !Reflect.isEnumValue(block)) return null;
		final elem: Null<Dynamic> = singleCleanElem(Type.enumParameters(cast block), false);
		if (elem == null) return null;
		final inner: Dynamic = elem.node;
		// Gates 4/5 reach the try/catch through its TAIL only. Every body but the last is followed by
		// a `catch` keyword, which seals it; the last one ends the whole construct, so a de-braced tail
		// ending on an else-less `if` would capture an `else` written after the try/catch - which is
		// exactly what those braces were holding shut. `suppress` (`opt._ssbSuppress`) is the frame the
		// enclosing `if` arms on a then-body that renders without braces.
		return if (inner == null || !Reflect.isEnumValue(inner) || !innerSelfTerminates(cast inner) || isSplice(inner))
			null
		else if (keepTrail && suppress && tailDanglingIf(inner))
			null
		else if (keepTrail)
			inner
		else
			withoutExprTrail(cast inner);
	}

	/**
	 * `inner` with its optional trailing `;` slot cleared, or `null` when its kind has no such slot.
	 * The slot sits at index 1 of the `@:trailOpt(';')` ctors (locked by unit tests); `ExprStmt` is the
	 * only kind whose terminator is decided by that slot ALONE, which is what makes it the only kind a
	 * `;`-forbidden position accepts.
	 */
	private static function withoutExprTrail(inner: EnumValue): Null<Dynamic> {
		if (Type.enumConstructor(inner) != 'ExprStmt') return null;
		final en: Null<Enum<Dynamic>> = Type.getEnum(cast inner);
		if (en == null) return null;
		final ps: Array<Dynamic> = Type.enumParameters(inner);
		if (ps.length < 2) return null;
		ps[1] = false;
		return Type.createEnum(en, 'ExprStmt', ps);
	}

	/**
	 * One body under the group verdict. Verdict `1` braces a bare body through `wrapInBlock` — the same
	 * constructor gate 7's repair arm and `valueBraceSymmetry` use, so the block is SYNTHESIZED and the
	 * real writer renders it, which is what keeps `fmt` idempotent. Verdict `2` strips the braces.
	 * Anything already in the wanted shape, and any value a wrap would break, comes back untouched.
	 */
	private static function trySubstBody(
		body: Dynamic, verdict: Int, blockCtor: String, keepTrail: Bool, suppress: Bool, lift: Null<(EnumValue) -> Dynamic>
	): Dynamic {
		if (verdict == 0 || body == null || !Reflect.isEnumValue(body)) return body;
		final ctor: String = Type.enumConstructor(cast body);
		return if (verdict == 1)
			ctor == blockCtor || TRY_WRAP_SKIP_CTORS.contains(ctor) ? body : wrapInBlock(cast body, blockCtor, lift)
		else if (ctor != blockCtor)
			body
		else
			tryDeBraced(body, keepTrail, suppress) ?? body;
	}

	/**
	 * The try body followed by every catch clause's body, in RENDER order. A body-less `catch (e:T)`
	 * (the `@:optional @:absentOn('}')` shape) contributes `null`, which fails every gate — the group
	 * then keeps its braces rather than reasoning about a body that is not there.
	 */
	private static function tryGroupBodies(body: Dynamic, catches: Null<Array<Dynamic>>): Array<Dynamic> {
		final out: Array<Dynamic> = [body];
		if (catches != null) for (c in catches) {
			final node: Dynamic = triviaNode(c);
			out.push(hasStructField(node, 'body') ? Reflect.field(node, 'body') : null);
		}
		return out;
	}

	/**
	 * The `if` an else body continues a chain with: an `else if` itself, or an `else { if … }` block that
	 * would lose its braces and read as one. Null when the else ends the chain.
	 */
	private static function elseIfLink(ifStmt: Any, drop: Bool, suppress: Bool): Null<Any> {
		final elseBody: Any = elseBodyOf(ifStmt);
		if (elseBody == null || !Reflect.isEnumValue(elseBody)) return null;
		final inner: Null<Any> = Type.enumConstructor(cast elseBody) == 'IfStmt'
			? elseBody
			: deBracedElem(
				elseBody, drop, suppress, false, false, Reflect.field(ifStmt, 'elseBodyTrailPresent') == true, false, false
			)?.node;
		return inner == null || !Reflect.isEnumValue(inner) || Type.enumConstructor(cast inner) != 'IfStmt' ? null : paramAt(cast inner, 0);
	}

	/**
	 * Would the bare text of a statement `try` ending on `v` read back as a statement `try`? Its bare form
	 * closes on a `;` of its own, so a last body that ends on `}` — or whose expression form swallows that
	 * `;`, as `for` and an else-less `if` do — leaves nothing to close on: the text parses as a value `try`,
	 * which is laid out by other rules, and the group keeps its braces rather than move to those on re-read.
	 * Every kind the group can de-brace is listed; anything else answers no, which only keeps braces.
	 */
	private static function staysStatementTry(v: Any, drop: Bool, symmetry: Bool, suppress: Bool, loopGuard: Bool): Bool {
		if (v == null || !Reflect.isEnumValue(v)) return false;
		final e: EnumValue = cast v;
		final ctor: String = Type.enumConstructor(e);
		return switch ctor {
			case 'IfStmt':
				final ifStmt: Null<Any> = paramAt(e, 0);
				final elseBody: Null<Any> = elseBodyOf(ifStmt);
				elseBody != null
					&& !chainForcesBraces(ifStmt, drop, symmetry, suppress, loopGuard)
					&& staysStatementTry(elseBody, drop, symmetry, suppress, loopGuard);
			case 'BlockStmt':
				final elem: Null<{ node: Any }> = deBracedElem(v, drop, suppress, false, false, false, false, false);
				elem != null && staysStatementTry(elem.node, drop, symmetry, suppress, loopGuard);
			case _: STATEMENT_TRY_TAIL_CTORS.contains(ctor);
		};
	}

	/**
	 * Is `v` — a body that carries no braces already — legal where it stands? Only reached for the
	 * statement form (the value forms never de-brace, so their verdict short-circuits before this), so
	 * `v` is an `HxStatement`: in a `;`-forbidden position it has to be an `ExprStmt` whose trail slot
	 * is already clear, and in the last position anything the parser produced is legal by construction.
	 */
	private static function bareLegalAt(v: Dynamic, last: Bool): Bool {
		if (last) return true;
		if (v == null || !Reflect.isEnumValue(v)) return false;
		final e: EnumValue = cast v;
		if (Type.enumConstructor(e) != 'ExprStmt') return false;
		final ps: Array<Dynamic> = Type.enumParameters(e);
		return ps.length >= 2 && ps[1] != true;
	}

	/** Whether a catch clause's body slot recorded a source `;` after it (`catch (e) { … };`). */
	private static function catchCarriesSemi(clause: Any): Bool {
		final node: Any = hasStructField(clause, 'node') ? Reflect.field(clause, 'node') : clause;
		return hasStructField(node, 'bodyTrailPresent') && Reflect.field(node, 'bodyTrailPresent') == true;
	}

	/**
	 * Whether `v` is a quotation's splice, bare or as the one expression of an `ExprStmt`. What the macro splices may be a
	 * block or a declaration, so the brace policy neither wraps such a branch, nor strips the braces around it, nor lets it
	 * decide a group's symmetry - the writer's side of `BranchChain.isSplice`.
	 */
	private static function isSplice(v: Null<Any>): Bool {
		if (v == null || !Reflect.isEnumValue(v)) return false;
		final ctor: String = Type.enumConstructor(cast v);
		return ctor == 'ExprStmt' ? isSplice(paramAt(cast v, 0)) : SPLICE_CTORS.contains(ctor);
	}

	/** A present branch value whose ctor is none of `bracedCtors`. */
	private static function isBareOf(branch: Null<Any>, bracedCtors: Array<String>): Bool {
		return Reflect.isEnumValue(branch) && !bracedCtors.contains(Type.enumConstructor(cast branch));
	}

}
