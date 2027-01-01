package anyparse.query;

using Lambda;

import anyparse.query.CondBranchProjection.CondBranchRun;
import anyparse.query.CondDirectives.CondDirective;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.runtime.Input;
import anyparse.runtime.Span;
import anyparse.runtime.StringInput;

/**
 * One `#if ... #end` region a grammar captured RAW, as `CondRegionScan.opaqueCondRegions`
 * reports it: `region` is the directive region itself — what a diagnostic quotes and what
 * `fmt` leaves byte-for-byte — and `gaps` the byte runs inside the node that no child covers,
 * the narrower set a fail-closed text scan is allowed to read.
 */
typedef OpaqueCondRegion = {

	/** The projected ctor the grammar fell back to — one of `RefShape.opaqueCondRegionKinds`. */
	final kind: String;

	final region: Span;
	final gaps: Array<Span>;

	/**
	 * The node's own children lying wholly INSIDE `region` — the parts of it the writer
	 * formats like any other subtree. Empty for a wholly-raw region; non-empty for the
	 * ctors that keep only their unbalanced HEAD raw.
	 */
	final formatted: Array<Span>;

};

/**
 * The seams `RefactorSupport.condArmDeclarations` reads while scanning one conditional region's
 * arms for a declaration of `name` — the grammar's conditional and declaration vocabularies plus
 * the file's directives the branch splitter reads, gathered once per `exclusiveBranchRedeclaration` call.
 */
private typedef ArmScan = {
	final name: String;
	final condKind: String;
	final declKinds: Array<String>;
	final metaKinds: Array<String>;
	final elseKeywords: Array<String>;
	final directives: Array<CondDirective>;
	final shape: RefShape;
};

/**
 * Conditional-compilation regions, as far as an ANALYSIS can see them. A `#if` region is the
 * one construct whose contents the projected tree may not carry: an unparsed splice is raw
 * bytes, and a declaration that exists only under one set of build flags is invisible to any
 * scan of the other arm.
 *
 * So the module answers two questions. Fail-closed: does an opaque region MENTION the name a
 * mutating op is about to rewrite (`opaqueCondRegionMentioning` and the diagnostics over it) —
 * if it might, the op refuses rather than rewriting half the arms. And structurally: which
 * declarations of a name does a region carry, one per arm (`condArmDeclarations`,
 * `exclusiveBranchRedeclaration`), so a duplicate-declaration verdict does not fire on two
 * arms of the same `#if`.
 */
@:nullSafety(Strict) final class CondRegionScan {

	/**
	 * Whether a projected node kind denotes a `#if … #end` region at all — a balanced block
	 * `Conditional`, an expression `ConditionalExpr`, or one of the raw-capture splices.
	 *
	 * `RefShape.conditionalRegionKinds` is the whole vocabulary, and the grammar DERIVES it
	 * (see that field). Spelling the Haxe kinds inline here would put a grammar's ctor names inside a
	 * core that must not know them, and give the family two sources of truth of which only the other
	 * one — the shape — a grammar could override. The prefix half also carried the defect the sibling
	 * `isOpaqueCondRegionKind` documents, one convention-breaking ctor away from silence.
	 *
	 * The superset relation is load-bearing rather than incidental: everything opaque IS a
	 * conditional region, so a consumer that wants "region, modelled or not" reads this and a
	 * consumer that wants "and its bytes project nothing" reads the sibling. A grammar that
	 * declares neither answers false here, which is right for one with no conditional
	 * compilation and is the same answer the hard-coded form gave it.
	 */
	public static inline function isConditionalKind(kind: String, shape: RefShape): Bool {
		final kinds: Array<String> = shape.conditionalRegionKinds ?? [];
		return kinds.contains(kind);
	}

	/**
	 * Whether `kind` is one of the RAW-CAPTURE fallback ctors a grammar reaches when a
	 * `#if … #end` region is not a balanced subtree in its position — the fail-closed gate
	 * `opaqueCondRegions` walks with.
	 *
	 * `RefShape.opaqueCondRegionKinds` holds EXACT ctor names, and no grammar writes them: the macro
	 * derives them from the raw-capture TERMINALS the grammar marks. That is what the two earlier
	 * spellings of this field could not do. A hand-written list goes stale the moment the grammar gains a
	 * raw-capture ctor — `rename` then rewrites a declaration and leaves its reference inside `return #if
	 * nodejs target; #else 2; #end` on the old name, `Unknown identifier : target` under `-D nodejs`,
	 * with no diagnostic. Reading the list as ctor-name PREFIXES makes the FAMILY the unit and leaves a
	 * narrower hole of the same shape: a ctor named outside the convention, which the pin guarding the
	 * list cannot see either, since it checks that same convention.
	 *
	 * Renaming one such ctor and changing nothing else turns the reproducer above from a loud
	 * refusal into a silent rewrite under the prefix list, and leaves this one's refusal unchanged:
	 * the ctor still holds an `HxCondSpliceClosedRegion`, and that is what the derivation reads.
	 *
	 * A list that is too WIDE costs almost nothing here, which is why erring that way is
	 * right: it only decides which nodes the GAP analysis examines, and a ctor whose interior
	 * the grammar does model contributes no unmodelled bytes for the mention scan to read.
	 * `CondSpliceOpExpr` is the proof — every operand of its branch is a real node, so a rename
	 * through one of them already succeeds today even though the kind is on the list.
	 */
	public static inline function isOpaqueCondRegionKind(kind: String, shape: RefShape): Bool {
		final kinds: Array<String> = shape.opaqueCondRegionKinds ?? [];
		return kinds.contains(kind);
	}

	/**
	 * The span of an UNPARSED conditional-compilation region inside `scope` whose raw bytes
	 * spell `name` as a standalone identifier, or null when no region there could hold one.
	 *
	 * `RefShape.opaqueCondRegionKinds` names the ctors a grammar falls back to when a
	 * `#if … #end` region is not a balanced subtree. Such a node keeps its CONTINUATION as a
	 * child (the tail operand, the shared body, the statement after `#end`) and drops the
	 * region itself: nothing in it projects. So the unmodelled bytes are exactly the parts of
	 * the node's own span that no child covers, which is what this returns — the region text
	 * a diagnostic quotes back, not the whole node.
	 *
	 * Asked by TEXT because there is no tree to ask. That makes the test conservative in the
	 * one direction that is safe: a mention bound to some OTHER binding of the same name, or
	 * one sitting in a comment or a string literal inside the region, refuses a rename that
	 * would have been fine. Being wrong the other way is a silent miscompile in whichever
	 * build defines the condition, and no scan of a region with no nodes can do better.
	 * Standalone-identifier matching rather than a bare substring: a real reference is a
	 * token, so `tagName` does not count as a mention of `tag`, and an interpolated `$tag`
	 * still does (a `$` is not an identifier character).
	 *
	 * The one run the scan must NOT read is the region's OWN directives. They sit in the gaps
	 * like everything else the model dropped, and they carry identifier-shaped tokens that name
	 * no binding: a condition names build flags, `#end` and `#else` name nothing. So a local
	 * `debug` beside `#if debug` was refused by the directive guarding it, and a local `end`
	 * beside the region's own `#end` by the closer - a pre-existing fail-CLOSED refusal, safe
	 * and wrong. `CondDirectives.scan` delimits them, keyword plus condition, and the mention
	 * scan reads only what is left. It cannot hide a real occurrence: the branch bodies between
	 * the directives are untouched, and a condition is not an expression over bindings in any
	 * grammar that has one, so a reference written inside the region still refuses.
	 *
	 * CONSUMED BY BOTH SUBSYSTEMS, which is why the mutating ops and `lint --fix` are not in
	 * fact asymmetric over an unparsed region: the name-driven ops ask through
	 * `opaqueCondRegionInAny`, and the one CHECK whose fix is itself a rename (`naming`) asks
	 * this directly. No other check needs it — their fixes are span-local rewrites of
	 * constructs the tree DID project, a region with no interior nodes yields no edit, and the
	 * writer re-emits it byte-verbatim.
	 */
	public static function opaqueCondRegionMentioning(scope: QueryNode, source: String, name: String, shape: RefShape): Null<Span> {
		if (name.length == 0) return null;
		final regions: Array<OpaqueCondRegion> = opaqueCondRegions(scope, source, shape);
		if (regions.length == 0) return null;
		// The directive lines are part of the gap by construction — nothing projects them either —
		// and they are the one run inside it that CANNOT hold a reference: a condition names build
		// flags, and `#end` / `#else` name nothing at all. Read as ordinary bytes they refused a
		// rename of a local `debug` standing beside `#if debug`, and of one named `end` beside the
		// region's own `#end`. Scanned only when a region was found: the whole point of this
		// module is that the file holding one is rare.
		final directives: Array<Span> = CondDirectives.scan(source, shape, noLexicalMask).map(directive -> directive.span);
		for (region in regions)
			for (gap in region.gaps)
				for (run in outsideDirectives(gap, directives))
					if (SourceText.mentionsIdent(source, run, name)) return gap;
		return null;
	}

	/**
	 * Whether an UNPARSED conditional-compilation region under `scope` may leave an `if` open, so that an `else` written behind
	 * it would bind inside it in some configuration. No node shows such an `if`, so the grammar's own reader of region text
	 * answers (`RefShape.pairedIfRegionEnd`), and a region it does not read to the closing directive counts as open.
	 */
	public static function opaqueCondRegionLeavesIfOpen(scope: QueryNode, source: String, shape: RefShape): Bool {
		final regions: Array<OpaqueCondRegion> = opaqueCondRegions(scope, source, shape);
		if (regions.length == 0) return false;
		final regionEnd: Null<(input: Input, at: Int) -> Int> = shape.pairedIfRegionEnd;
		final keyword: Null<String> = shape.conditionalIfKeyword;
		if (regionEnd == null || keyword == null) return true;
		final openers: Array<CondDirective> = CondDirectives.scan(source, shape, noLexicalMask).filter(d -> d.keyword == keyword);
		final input: Input = new StringInput(source);
		return regions.exists(raw -> {
			// The raw text may start behind the keyword, at the condition, so the opener is the first one that ends past its start.
			final opener: Null<CondDirective> = openers.find(d -> d.span.to > raw.region.from);
			if (opener == null) return true;
			final from: Int = opener.span.from + keyword.length;
			return regionEnd(input, from) == from;
		});
	}

	/**
	 * Every `#if ... #end` region under `scope` that the parser captured RAW — one record per
	 * opaque node, in document order, each carrying the region's own span and the byte runs
	 * inside it that no child covers.
	 *
	 * This is the predicate behind two user-visible behaviours that read as unrelated: a
	 * name-driven mutating op REFUSES over such a region (nothing in it projects, so a rewrite
	 * would part-apply), and `fmt` LEAVES it byte-for-byte while reformatting everything around
	 * it. Neither is about how the region's braces balance — `#if x if (c) { g(); } else #end
	 * h();` has an equal number of `{` and `}` and is opaque, while the same region without the
	 * trailing `else` is an ordinary `Conditional` and formats. What decides it is whether the
	 * bytes between the directives are a balanced subtree IN THEIR GRAMMATICAL POSITION; when
	 * they are not, the grammar falls back to one of `RefShape.opaqueCondRegionKinds`.
	 *
	 * `region` runs from the FIRST unmodelled byte to the LAST — not from the node's own start,
	 * which is a different place in half the shapes: a `CondSpliceTail` begins at the operand
	 * BEFORE its `#if` (`s.replace(...) #if sys .replace(...) #end`), so quoting the node would
	 * bury the directive under a hundred characters of leading call chain. Bounding by the gaps
	 * instead lands on the `#if` in every shape and stops at the `#end`, keeping the in-branch
	 * children between them (the operands of a `CondSpliceOpExpr` are inside the region) and
	 * dropping the continuation after it. A gap of pure WHITESPACE is not an unmodelled byte at
	 * all — it is layout between two children — and counting one extended the quote past the
	 * `#end` into the shared body it precedes; those are filtered, which also cannot change the
	 * mention scan above, since no identifier occurs in whitespace. A node left with no gap
	 * yields no record: there is nothing the model dropped.
	 */
	public static function opaqueCondRegions(scope: QueryNode, source: String, shape: RefShape): Array<OpaqueCondRegion> {
		// The grammar declares no raw-capture family at all — no conditional compilation, so no
		// region to walk for. Read here rather than per node: the predicate below re-reads the
		// same field, and this is the one answer that skips the whole walk.
		final kinds: Array<String> = shape.opaqueCondRegionKinds ?? [];
		final out: Array<OpaqueCondRegion> = [];
		if (kinds.length == 0) return out;
		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			if (span != null && isOpaqueCondRegionKind(node.kind, shape)) {
				final gaps: Array<Span> = unmodelledGaps(node, span).filter(g -> source.substring(g.from, g.to).trim().length > 0);
				if (gaps.length > 0) {
					final region: Span = new Span(gaps[0].from, gaps[gaps.length - 1].to);
					out.push({
						kind: node.kind,
						region: region,
						gaps: gaps,
						formatted: childrenInside(node, region)
					});
				}
			}
			for (c in node.children) walk(c);
		}
		walk(scope);
		return out;
	}

	/**
	 * The fail-closed diagnostic every MUTATING op shares for an unparsed conditional-compilation
	 * region that mentions `name`, or null when `scope` holds none.
	 *
	 * One builder rather than a message per op: the refusal is the same fact everywhere (the model
	 * dropped these bytes, so no rewrite can be complete over them), and a reader who has met it
	 * once should recognise it from any op. `what` is the op's own subject, spelled as its other
	 * diagnostics spell it (`rename of "x"`, `inline of "f"`); `file` is included only when the op
	 * works over more than one, where a bare line:col would not locate the region.
	 */
	public static function opaqueCondRegionDiagnostic(
		source: String, scope: QueryNode, name: String, shape: RefShape, what: String
	): Null<String> {
		final region: Null<Span> = opaqueCondRegionMentioning(scope, source, name, shape);
		if (region == null) return null;
		final at: Position = region.lineCol(source);
		return '$what is unsafe: the unparsed conditional-compilation region at ${at.line}:${at.col} spells "$name" in bytes'
			+ ' the parser captured raw (${SourceText.regionExcerpt(source, region)}), so no scan can see that occurrence and the'
			+ ' rewrite would leave it on the old name - restructure the region into a balanced #if first';
	}

	/**
	 * The first `opaqueCondRegionDiagnostic` any of `files` yields for `name`, prefixed with the
	 * file it came from, or null when none does.
	 *
	 * The multi-file arm every CROSS-file mutating op needs, as one pre-pass rather than a check
	 * threaded through each op's own rewrite loop: the refusal is atomic — a region anywhere in the
	 * scope defeats the whole edit set — so deciding it before the first edit is both cheaper and
	 * the only order that cannot half-apply. The file prefix is load-bearing here where the
	 * single-file arm's bare line:col is not: one coordinate names no file.
	 */
	public static function opaqueCondRegionInAny(
		files: Array<{ final file: String; final source: String; final tree: QueryNode; }>, name: String, shape: RefShape, what: String
	): Null<String> {
		for (f in files) {
			final opaque: Null<String> = opaqueCondRegionDiagnostic(f.source, f.tree, name, shape, what);
			if (opaque != null) return '${f.file}: $opaque';
		}
		return null;
	}

	/**
	 * The span of a declaration of `name` under `scope` whose EXISTENCE depends on build flags while
	 * another declaration of the same name is already in effect where it sits, or null when no
	 * conditional-compilation region there creates that ambiguity.
	 *
	 * A conditional-compilation branch is NOT a scope — a name declared inside `#if` stays visible past
	 * the `#end` — while the arms are mutually exclusive, so the tree carries declarations of which only
	 * some exist in any one build. Every reference past the `#end` resolves to exactly one of them, which
	 * makes a rename or an escape analysis correct for that configuration and wrong for the other. Two
	 * shapes create it, and both are reported:
	 *
	 * - the name declared on TWO OR MORE arms of one region;
	 * - the name declared on ONE arm while a declaration ALREADY IN EFFECT there also carries it — a
	 *   sibling declaration BEFORE the region, a parameter of the enclosing function, or either of
	 *   those in an ENCLOSING statement list. In the configuration the arm is compiled out of, the
	 *   reference falls through to that declaration instead.
	 *
	 * An arm's declaration may sit inside a NESTED region: the inner `#end` does not end the outer arm,
	 * so the scan recurses and attributes it to the arm that holds it.
	 *
	 * A declaration AFTER the region is not this shape: it is in effect in every configuration from its own
	 * position on, which is where the references that could differ live. Neither is a SEQUENTIAL
	 * re-declaration in one block or in one arm — `ScopeFrame` resolves those by position, so a reference
	 * past the second declaration answers the second, and `rename` / `extract-method` both produce correct
	 * output — for a loop body, a try/catch, a case branch, a second binding shadowing a parameter, a
	 * closure declared between the two, a self-reading `var x = x + 1` and two declarations inside ONE arm
	 * alike.
	 *
	 * Two conservative edges, both refusing: the declaration test is `BinderScan.statementDeclaredNames`,
	 * which counts a continuation declarator or a named function literal nested in a block or a branch of
	 * the statement though the compiler scopes it there; and it descends a single-child wrapper, so an arm
	 * whose only statement is a BLOCK declaring the name counts as declaring it even though a block-scoped
	 * declaration cannot be read past the `#end`. That direction refuses, which is the safe one; the same
	 * descent is what lets a lone-statement NESTED region be seen at all.
	 */
	public static function exclusiveBranchRedeclaration(
		scope: QueryNode, source: String, name: String, plugin: GrammarPlugin, shape: RefShape
	): Null<Span> {
		final kind: Null<String> = shape.conditionalMemberKind;
		final keywords: Null<Array<String>> = shape.conditionalElseKeywords;
		if (kind == null || keywords == null) return null;
		// Re-bound to non-null locals: strict null-safety narrowing does not reach into an
		// anonymous-structure literal.
		final condKind: String = kind;
		final elseKeywords: Array<String> = keywords;
		// No `#if` in the file means no region to read, and the walk below is per node — so the
		// overwhelmingly common file skips it on one string scan, as the branch projection does.
		if (source.indexOf(shape.conditionalIfKeyword ?? '#if') == -1) return null;
		final scan: ArmScan = {
			name: name,
			condKind: condKind,
			declKinds: TypeResolver.blockScopedValueDeclarationKinds(shape),
			metaKinds: plugin.metaShape().metaKinds,
			elseKeywords: elseKeywords,
			directives: CondDirectives.scan(source, shape, plugin.lexicalRegions.bind(source)),
			shape: shape
		};
		// A PARAMETER is in effect for the whole body, so it is an "already in effect" declaration
		// for every region under it - the same standing a sibling declaration before the region has.
		final params: Array<String> = shape.paramKinds ?? [];
		final shadowsParam: Bool = scope.children.exists(c -> params.contains(c.kind) && c.name == name);
		// A reference past the `#end` binds to a declaration whose EXISTENCE depends on build flags
		// in two shapes, and `inEffect` is what separates them from the safe rest: the name on two
		// arms of one region, and the name on ONE arm while a declaration ALREADY IN EFFECT there
		// also carries it - in the configuration the arm is compiled out of, the reference falls
		// through to that one instead. Already in effect means a sibling declaration BEFORE the
		// region, a parameter, or either of those in an ENCLOSING statement list, which is what the
		// `inherited` argument carries down: a local declared in an outer block is visible in the
		// inner one and a rename of the arm's own declaration breaks the same way there.
		// A sibling declaration AFTER the region is safe: it is in effect in every configuration
		// from its own position on, which is where the references that could differ live.
		function walk(node: QueryNode, inherited: Bool): Null<Span> {
			var inEffect: Bool = inherited;
			for (c in node.children) {
				if (c.kind == scan.condKind) {
					final decls: Array<QueryNode> = condArmDeclarations(c, scan);
					if (decls.length > 1) return decls[1].span;
					if (decls.length == 1) {
						if (inEffect) return decls[0].span;
						inEffect = true;
					}
				} else if (declares(c, scan)) {
					inEffect = true;
				}
				final found: Null<Span> = walk(c, inEffect);
				if (found != null) return found;
			}
			return null;
		}
		return walk(scope, shadowsParam);
	}

	/**
	 * Whether `node` is a `#if ... #end` region that declares NOTHING and guards
	 * only modifiers / metadata - `#if !flash inline #end` or
	 * `#if (haxe_ver >= 4.2) extern #else @:extern #end` sitting in front of the
	 * member they qualify. The grammar projects such a region as an ordinary
	 * `Conditional` SIBLING of the decl, exactly like the plain `(Public)(Static)`
	 * modifier siblings around it, so without this test `declGroupSpan` stopped its
	 * walk-back at the region and the decl group began AFTER it.
	 *
	 * That truncation is silent and it changes MEANING: a reorder (`member-order --fix`) moves the
	 * declaration out from under its own guard and leaves the guard in place for whichever member slides
	 * up into that slot - a `#if (!flash && !debug) inline #end` stays put and the `public inline
	 * function` that moves under it becomes `inline inline` (`Duplicate access modifier inline`), and a
	 * run of `@:from #if ... extern #else @:extern #end` prefixes is left behind and re-attached to
	 * unrelated properties (`@:from cast functions must be static`).
	 *
	 * A region that declares a MEMBER is a different construct entirely - it owns that
	 * member rather than qualifying the next one - so a region with a child that is
	 * neither a modifier / annotation nor one of the bare declaration-STARTING keywords
	 * (`COND_DECL_PREFIX_KEYWORD_KINDS`) is deliberately not folded here. Those keywords
	 * had to be added: `#if (haxe_ver >= 4.2) enum #else @:enum #end` carries a bare
	 * `EnumKw` in its true branch, so a modifier-and-annotation-only test read the region
	 * as a declaration of its own and `move` cut the abstract out from under it,
	 * leaving `enum` standing in front of the next declaration (`Unexpected @`).
	 */
	public static function isConditionalModifierRegion(node: QueryNode): Bool {
		return node.kind == MemberKinds.CONDITIONAL_REGION_KIND && node.children.length > 0 && node.children.foreach(
			c -> MemberKinds.MODIFIER_META_KINDS.contains(c.kind) || MemberKinds.COND_DECL_PREFIX_KEYWORD_KINDS.contains(c.kind)
		);
	}

	/** Whether `node`'s subtree holds a `#if…#end` region of any projection (`isConditionalKind`). */
	public static function holdsConditionalRegion(node: QueryNode, shape: RefShape): Bool {
		return isConditionalKind(node.kind, shape) || node.children.exists(child -> holdsConditionalRegion(child, shape));
	}

	/**
	 * The non-code mask `CondDirectives.scan` is given here: NONE, deliberately, and this is the one
	 * consumer for which that is the more precise read rather than a shortcut.
	 *
	 * Every other consumer asks the lexer which `#if` is real, because it is scanning ordinary source
	 * where one may sit in a comment or a string. This one scans only the GAPS of a region the parser
	 * captured raw, and the two directions of the lexer's answer are not symmetric there. Masking a
	 * directive-shaped token that turns out to live in a comment or a string can only drop a mention
	 * that lives in that same comment or string - a refusal this function's own doc already calls one
	 * it would rather not make. Failing to mask a real directive keeps a refusal that is simply wrong,
	 * and the lexer does lose directives: an unterminated literal earlier in the file swallows the rest
	 * of it as non-code, which is a choice the reader makes for its OTHER consumers.
	 *
	 * So no lexical answer can make this gate fail OPEN, and consulting one can make it refuse where it
	 * should not. A named function rather than an inline `() -> []` so the divergence from the reader's
	 * every other caller is visible at the call site.
	 */
	private static function noLexicalMask(): Array<LexRegion> {
		return [];
	}

	/**
	 * The parts of `gap` that none of `masked` covers, in source order. `masked` is the directive
	 * run list, which `CondDirectives.scan` emits in source order and non-overlapping (it resumes
	 * the walk at each directive's own end), so one sweep answers it.
	 */
	private static function outsideDirectives(gap: Span, masked: Array<Span>): Array<Span> {
		final out: Array<Span> = [];
		var at: Int = gap.from;
		for (run in masked) if (run.to > at) {
			if (run.from >= gap.to) break;
			if (run.from > at) out.push(new Span(at, run.from));
			if (run.to >= gap.to) return out;
			at = run.to;
		}
		if (at < gap.to) out.push(new Span(at, gap.to));
		return out;
	}

	/**
	 * The parts of `span` that none of `node`'s direct children cover — the bytes the model
	 * dropped. Children are taken in span order and a child with no span contributes nothing,
	 * which widens the gap rather than narrowing it: the safe direction for a fail-closed gate.
	 */
	private static function unmodelledGaps(node: QueryNode, span: Span): Array<Span> {
		final covered: Array<Span> = [ for (c in node.children) if (c.span != null) (c.span: Span) ];
		covered.sort(Span.byFrom);
		final out: Array<Span> = [];
		var at: Int = span.from;
		for (c in covered) {
			if (c.from > at) out.push(new Span(at, c.from < span.to ? c.from : span.to));
			if (c.to > at) at = c.to;
		}
		if (at < span.to) out.push(new Span(at, span.to));
		return out;
	}

	/**
	 * The children of `node` whose whole span lies inside `region` — the parts of an
	 * opaque region the writer DOES format.
	 *
	 * A `#if` region is opaque because it is not a balanced subtree in its position, and
	 * for several ctors that is true of the HEAD only: `CondSpliceBlockTail` keeps the
	 * unbalanced `}` and the clause glued to it raw and parses the region's own block as
	 * an ordinary statement, and `CondSpliceOpExpr` keeps every operand a real node. The
	 * region span runs from the first unmodelled byte to the last, so those children sit
	 * INSIDE it — which is what tells a diagnostic that "left byte-for-byte" is a claim
	 * about the head, not about the region.
	 *
	 * Asked structurally rather than off a second kind list: the split is a property of
	 * the tree the grammar produced, so a ctor that gains or loses a structural field
	 * cannot leave a hand-kept list stale. Children reaching PAST the region (the tail
	 * after `#end`, the shared body of a block-open) are not inside it and do not count.
	 */
	private static function childrenInside(node: QueryNode, region: Span): Array<Span> {
		final out: Array<Span> = [];
		for (c in node.children) {
			final s: Null<Span> = c.span;
			if (s != null && s.from >= region.from && s.to <= region.to) out.push(s);
		}
		return out;
	}

	/**
	 * The declarations of `scan.name` this conditional region carries, ONE per arm that declares it,
	 * in arm order — the per-region half of `exclusiveBranchRedeclaration`.
	 *
	 * A run whose candidate is a NESTED region contributes that region's own declaration: the nested
	 * `#end` does not end the enclosing arm, so a declaration under it is still visible past the outer
	 * one. Two arms of a nested region already carry the name on mutually exclusive arms, and that
	 * verdict is returned as it stands, whatever the enclosing region does. A run contributes at most
	 * one declaration: a SEQUENTIAL re-declaration inside one arm resolves by position like any other
	 * and is not this shape.
	 *
	 * When the splitter refuses the region's shape it reports null runs and which arm a declaration
	 * belongs to is unknown; every top-level declaration among the flat children is then counted as its
	 * own arm's, which is the refusing direction. On that path alone the caller's message overstates
	 * what was established — two SEQUENTIAL declarations inside one arm would also reach it — but no
	 * constructed input makes `CondBranchProjection.monotonicChildSpans` refuse, so the message is left
	 * as the reachable paths need it rather than split for a path nothing can exercise.
	 */
	private static function condArmDeclarations(region: QueryNode, scan: ArmScan): Array<QueryNode> {
		final runs: Null<Array<CondBranchRun>> = CondBranchProjection.conditionalBranchRuns(region, scan.elseKeywords, scan.directives);
		final out: Array<QueryNode> = [];
		if (runs == null) {
			for (c in region.children) if (declares(c, scan)) out.push(c);
			return out;
		}
		for (run in runs) for (n in run.nodes) {
			if (n.kind == scan.condKind) {
				final nested: Array<QueryNode> = condArmDeclarations(n, scan);
				if (nested.length > 1) return nested;
				if (nested.length == 0) continue;
				out.push(nested[0]);
				break;
			}
			if (!declares(n, scan)) continue;
			out.push(n);
			break;
		}
		return out;
	}

	/** Whether the statement `stmt` declares `scan.name` into the statement list holding it (`BinderScan.statementDeclaredNames`). */
	private static function declares(stmt: QueryNode, scan: ArmScan): Bool {
		return BinderScan.statementDeclaredNames(stmt, scan.declKinds, scan.metaKinds, scan.shape).contains(scan.name);
	}

}
