package anyparse.query;

import anyparse.check.Check.Violation;
import anyparse.check.Severity;
import anyparse.check.common.design.ExtractRepeatedExpression;
import anyparse.check.common.types.ExplicitLocalType;
import anyparse.query.Constructs;
import anyparse.runtime.LineEnding;
import anyparse.runtime.Span;

using anyparse.util.Strings;
using Lambda;

/**
 * Outcome of an `ExtractVar.extractVar` call. `Ok` carries the
 * format-preserving rewritten source, the occurrences it replaced, the
 * equal occurrences its function body holds and whether some reading the
 * same value were left because no point dominates them; `Err` carries a human-readable
 * diagnostic (cursor not on an expression start, the enclosing statement
 * not inside a `{ }` block, a post-rewrite re-parse failure). Modelled as
 * a sum type so the CLI maps it to stdout vs. stderr + a non-zero exit
 * without a sentinel-string convention. Mirrors `InlineResult`.
 */
enum ExtractResult {
	Ok(text: String, replaced: Int, equal: Int, guarded: Bool);
	Err(message: String);
}

/**
 * Scope-correct, format-preserving extract-variable — the third
 * refactoring operation built on the query engine, the inverse of
 * `Inline`.
 *
 * Given a cursor on the START of an expression, the extract:
 *
 *  1. Parses the source and inverts the printed `apq refs` column to a
 *     raw offset, identically to `Rename` / `Inline`.
 *  2. Selects the OUTERMOST expression node whose `span.from` equals the
 *     cursor — the expression with the maximum `span.to` among the
 *     expression-kind nodes starting there (structural nodes —
 *     statements, declarations, members, param wrappers — are excluded).
 *  3. Hoists that expression into a fresh `final <name> = <expr>;`
 *     inserted on its own line immediately before the nearest enclosing
 *     block-level statement, at that statement's indentation, and
 *     replaces with `<name>` every equal occurrence reading the same value
 *     that one point reaching the earliest on every path, with no write
 *     between, dominates (`ExtractRepeatedExpression.hoistRun`).
 *  4. Re-parses the result; an unparseable rewrite is rejected.
 *
 * The enclosing statement must be a DIRECT CHILD of a `{ }` block
 * container (a function body or a nested brace block). The hoist is
 * therefore refused when the target's nearest statement ancestor is not
 * a block child — e.g. an expression buried in a braceless
 * `if (c) return expr;` then-branch, whose `ReturnStmt` parent is the
 * `IfStmt`, not a block. Extracting the CONDITION of such an `if` / `while`
 * is allowed, because the `IfStmt` / `WhileStmt` that owns the condition
 * IS a block child.
 *
 * No parenthesisation is needed: the hoisted decl is a fresh assignment
 * context and the use-site replacement is a bare identifier. The temp is
 * declared `final` — it is single-assignment, matching the project's
 * immutability default — and annotated with the type the structural
 * ladder of `ExplicitLocalType` names without a compiler; when it names
 * none (a field chain, a bare `[]` / `null`) the local stays untyped.
 *
 * `line` / `col` are 1-based, as `apq refs` prints them.
 */
@:nullSafety(Strict) final class ExtractVar {

	/**
	 * Node kinds that are STRUCTURAL — never a valid extraction target.
	 * The exclusion is suffix-based so the few literal members below cover
	 * only the kinds that have no distinguishing suffix. A node is
	 * structural when its kind ends with one of `STRUCTURAL_SUFFIXES` or
	 * equals one of these literals; everything else (operators, calls,
	 * literals, identifiers, field/index access, collections, `new`,
	 * ternaries, …) is an expression and eligible.
	 */
	private static final STRUCTURAL_KINDS: Array<String> = ['module', 'Module', 'Body', 'ClassDecl'];

	/**
	 * Kind suffixes that mark a node as structural (statements,
	 * declarations, members, fields, param wrappers). A target whose kind
	 * ends with any of these is excluded from selection.
	 */
	private static final STRUCTURAL_SUFFIXES: Array<String> = ['Stmt', 'Member', 'Field', 'Decl', 'Named', 'Required', 'Optional'];

	/**
	 * Block-container kinds: a `{ }` block whose direct children are
	 * statements. A function body parses as `BlockBody`; a nested brace
	 * block (loop / branch / bare block) parses as `BlockStmt`. The
	 * enclosing statement must be a direct child of one of these for the
	 * hoist to be safe.
	 */
	private static final BLOCK_KINDS: Array<String> = ['BlockBody', 'BlockStmt'];

	/**
	 * Binding-introducing kinds whose name would collide with the hoisted
	 * `final <name>`: parameters, locals, nested local functions, loop
	 * iterators, catch variables.
	 */
	private static final BINDING_DECL_KINDS: Array<String> = [
		'Required',
		'Optional',
		'VarStmt',
		'FinalStmt',
		'LocalFnStmt',
		'ForStmt',
		// The VALUE binder of `for (k => v in m)` — the loop node names only the KEY, so
		// without this a collision with `v` goes unseen and the new binding captures it.
		'KeyValueBinder',
		'CatchClause'
	];

	/**
	 * Extract the expression starting at `line:col` in `source` into a
	 * fresh `final <name> = <expr>;` hoisted before the enclosing
	 * block-level statement, replacing with `name` every occurrence equal to it
	 * that reads the same value (`ExtractRepeatedExpression.hoistRun`), or only
	 * the addressed one when `single`. The local carries the type the structural
	 * ladder of `ExplicitLocalType` names, untyped when it names none.
	 * `plugin` is the caller-owned grammar plugin, `file` the path the source
	 * is read from (the index resolves its members against it). Returns
	 * `Ok(rewritten, replaced, equal)` or an `Err` describing why the extraction
	 * could not be applied. The source is never mutated.
	 */
	public static function extractVar(
		source: String, line: Int, col: Int, name: String, plugin: GrammarPlugin, ?exactTo: Int, single: Bool = false,
		file: String = 'source'
	): ExtractResult {
		if (!name.isIdentifier()) return Err('new name "$name" is not a valid identifier');

		final tree: QueryNode = switch ParseGate.parse(plugin, source, 'source') {
			case Unparsed(message): return Err(message);
			case Parsed(parsed): parsed;
		};

		// line:col is 1-based, as apq refs / ast --at / source print.
		final cursor: Int = Span.offsetOf(source, line, col);

		final target: Null<QueryNode> = selectTargetExpr(tree, cursor, exactTo);
		if (target == null) return Err('no expression starts at position $line:$col (point at the first token of an expression)');
		final expr: QueryNode = target;
		final exprSpan: Null<Span> = expr.span;
		if (exprSpan == null) return Err('no expression starts at position $line:$col (point at the first token of an expression)');
		final targetSpan: Span = exprSpan;

		final hoist: HoistRun = single ? {
			run: [targetSpan],
			equal: 1,
			block: null,
			anchor: null,
			guarded: false
		} : ExtractRepeatedExpression.hoistRun(plugin, file, source, tree, expr);
		final block: Null<QueryNode> = hoist.block;
		// Several occurrences go under the statement `hoistRun` found dominating the earliest; a block this op cannot
		// hoist into leaves only the addressed occurrence.
		final anchor: Null<QueryNode> = hoist.anchor;
		final shared: Null<QueryNode> = block != null && BLOCK_KINDS.contains(block.kind) && anchor != null && isStatement(anchor.kind)
			? anchor : null;
		final run: Array<Span> = shared != null ? hoist.run : [targetSpan];
		final enclosingStmt: Null<QueryNode> = shared ?? findEnclosingBlockStmt(tree, expr);
		if (enclosingStmt == null) return Err('"$name": cannot extract — the enclosing statement is not inside a { } block');
		final stmt: QueryNode = enclosingStmt;
		final stmtSpan: Null<Span> = stmt.span;
		if (stmtSpan == null) return Err('"$name": cannot extract — the enclosing statement has no source span');
		final hoistSpan: Span = stmtSpan;

		// Refuse a name that already binds a parameter / local in the
		// enclosing function — the hoisted `final <name>` would shadow or
		// redeclare it (a compile error or a silent shadow).
		if (nameDeclaredInEnclosingFunction(tree, cursor, name))
			return Err('"$name" already names a parameter or local in this function — choose a different name to extract');

		// The hoisted decl is inserted at the start of the enclosing
		// statement's line, carrying that statement's leading indentation.
		final lineStart: Int = source.lineStart(hoistSpan.from);
		final indent: String = source.substring(lineStart, hoistSpan.from);
		if (!isAllWhitespace(indent)) return Err('"$name": enclosing statement shares its line — cannot extract cleanly');

		final declaration: Null<String> = hoistedDeclaration(
			plugin, source, new Span(targetSpan.from, trimmedEnd(source, targetSpan)), name
		);
		if (declaration == null) return Err('"$name": cannot extract — the grammar builds no declaration of the extracted value');

		final edits: Array<{ span: Span, text: String }> = [{ span: new Span(lineStart, lineStart), text: '$indent$declaration\n' }];
		for (s in run) edits.push({ span: new Span(s.from, trimmedEnd(source, s)), text: name });

		final rewritten: String = CanonicalEdit.applyEdits(source, edits);
		if (rewritten == source) return Err('extract of "$name" is a no-op');

		final unparsed: Null<String> = ParseGate.refusal(plugin, rewritten, 'rewritten source');
		return unparsed != null
			? Err(unparsed)
			: Ok(
				LineEnding.carry(source, annotate(rewritten, lineStart + indent.length, plugin, file)), run.length, hoist.equal,
				hoist.guarded
			);
	}

	/** Is `kind` a statement node (its kind ends with `Stmt`)? */
	private static inline function isStatement(kind: String): Bool {
		return kind.endsWith('Stmt');
	}

	/**
	 * Is `name` already declared as a parameter or local binding within the
	 * function enclosing `cursor`? The hoisted `final name = …` would shadow
	 * or redeclare it. Conservative + structural: scans the whole enclosing
	 * function for any binding-introducing node named `name` — no scope
	 * analysis, so a same-named binding in a disjoint sibling block
	 * over-refuses (safe). Returns false when `cursor` is not inside a
	 * function (the block-statement guard already covers that path).
	 */
	private static function nameDeclaredInEnclosingFunction(tree: QueryNode, cursor: Int, name: String): Bool {
		// Deepest function declaration whose span contains the cursor (a
		// function name always passes `innermostWhere`'s renameable filter).
		final fn: Null<QueryNode> = RefactorSupport.innermostWhere(tree, cursor, node -> MemberKinds.FN_DECL_KINDS.contains(node.kind));
		if (fn == null) return false;
		var found: Bool = false;
		function scan(node: QueryNode): Void {
			if (found) return;
			if (node.name == name && BINDING_DECL_KINDS.contains(node.kind)) found = true;
			for (c in node.children) scan(c);
		}
		scan(fn);
		return found;
	}

	/**
	 * The expression to extract: the LARGEST non-structural node starting exactly
	 * at `cursor` — co-starting operator chains (`a * 2 + 1` over `a * 2`) resolve
	 * to the widest, which is what a first-token cursor means. `exactTo` (from a
	 * `--match` address, whose node span is fully known) instead demands the exact
	 * end too, so a pattern extracts precisely the matched subexpression.
	 */
	private static function selectTargetExpr(tree: QueryNode, cursor: Int, ?exactTo: Int): Null<QueryNode> {
		var best: Null<QueryNode> = null;
		function walk(node: QueryNode): Void {
			final span: Null<Span> = node.span;
			if (span != null && span.from == cursor && !isStructural(node.kind) && (exactTo == null || span.to == exactTo)) {
				final current: Null<QueryNode> = best;
				final bestSpan: Null<Span> = current?.span;
				if (bestSpan == null || span.to > bestSpan.to) best = node;
			}
			for (c in node.children) walk(c);
		}
		walk(tree);
		return best;
	}

	/**
	 * The nearest statement ancestor of `target` that is a DIRECT CHILD of
	 * a `{ }` block container, or null when the target's nearest statement
	 * ancestor is not a block child (e.g. a sub-node of a braceless
	 * branch). Walks the tree carrying, per node, the innermost enclosing
	 * statement and whether that statement sits directly inside a block.
	 * When the walk reaches `target` (by identity), the carried statement
	 * is the hoist anchor — returned only if it is a block child.
	 */
	private static function findEnclosingBlockStmt(tree: QueryNode, target: QueryNode): Null<QueryNode> {
		var result: Null<QueryNode> = null;
		var found: Bool = false;
		function walk(node: QueryNode, nearestStmt: Null<QueryNode>, nearestIsBlockChild: Bool): Void {
			if (found) return;
			if (node == target) {
				found = true;
				if (nearestStmt != null && nearestIsBlockChild) result = nearestStmt;
				return;
			}
			final nodeIsBlock: Bool = BLOCK_KINDS.contains(node.kind);
			for (c in node.children) {
				if (found) return;
				if (isStatement(c.kind))
					walk(c, c, nodeIsBlock);
				else
					walk(c, nearestStmt, nearestIsBlockChild);
			}
		}
		walk(tree, null, false);
		return result;
	}

	/**
	 * Is `kind` structural (a statement / declaration / member / param
	 * wrapper) rather than an expression? Suffix-based with a short list
	 * of suffix-less literals.
	 */
	private static function isStructural(kind: String): Bool {
		return STRUCTURAL_KINDS.contains(kind) || STRUCTURAL_SUFFIXES.exists(suffix -> kind.endsWith(suffix));
	}

	/** Is every character of `s` an ASCII space / tab / carriage return? */
	private static function isAllWhitespace(s: String): Bool {
		for (i in 0...s.length) {
			final c: Int = s.fastCodeAt(i);
			if (c != ' '.code && c != '\t'.code && c != '\r'.code) return false;
		}
		return true;
	}

	/** The end of `span` with the trailing trivia a PEG span can swallow trimmed off, so no replaced range carries a dangling space. */
	private static function trimmedEnd(source: String, span: Span): Int {
		var end: Int = span.to;
		while (end > span.from && SourceText.isSpace(source.fastCodeAt(end - 1))) end--;
		return end;
	}

	/**
	 * `source` with the local declared at `declFrom` annotated by the type `ExplicitLocalType`'s structural ladder
	 * names for its initializer, or `source` unchanged when it names none — the same edit that rule's fix writes.
	 */
	private static function annotate(source: String, declFrom: Int, plugin: GrammarPlugin, file: String): String {
		final tree: Null<QueryNode> = ParseGate.parseOrNull(plugin, source);
		final kinds: Array<String> = plugin.refShape().localDeclKinds ?? [];
		final decl: Null<QueryNode> = tree == null
			? null
			: TreePath.ancestorsAt(tree, declFrom).find(n -> kinds.contains(n.kind) && n.span?.from == declFrom);
		final span: Null<Span> = decl?.span;
		if (span == null) return source;
		final finding: Violation = {
			file: file,
			span: span,
			rule: 'explicit-local-type',
			severity: Severity.Info,
			message: 'hoisted local'
		};
		final edits: Array<{ span: Span, text: String }> = new ExplicitLocalType().fix(source, [finding], plugin);
		return edits.length == 0 ? source : CanonicalEdit.applyEdits(source, edits);
	}

	/**
	 * The constant `name`, initialised to the expression copied from `span`, as the grammar spells it; null when it builds none.
	 */
	private static function hoistedDeclaration(plugin: GrammarPlugin, source: String, span: Span, name: String): Null<String> {
		final build: Null<Constructs> = plugin.constructs();
		final value: Null<Built> = build?.copied(source, span, Expression);
		return value == null ? null : build?.local(Constant, name, null, value)?.text;
	}

}
