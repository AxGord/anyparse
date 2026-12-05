package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.runtime.Span;

/**
 * One `apq cases` result: a `case` branch of a switch, its reportable source `span` (null when the grammar built
 * the branch without span tracking), and `patternKind` — the node kind of the branch pattern the query matched.
 */
@:nullSafety(Strict) final class CasesHit {

	public final caseBranch: QueryNode;
	public final span: Null<Span>;
	public final patternKind: String;

	public function new(caseBranch: QueryNode, span: Null<Span>, patternKind: String) {
		this.caseBranch = caseBranch;
		this.span = span;
		this.patternKind = patternKind;
	}

}

/**
 * `apq cases <Ctor> <file-or-dir>...` — match all switch case-patterns
 * whose top-level constructor is `<Ctor>`. THE precise answer to
 * "where is `case Foo(_):` written" — `apq search 'case Foo(_)'`
 * fails because case-patterns are not parseable as top-level
 * declarations/statements/expressions, and `apq mentions` over-matches
 * (imports, NewExpr, IdentExpr in non-pattern positions).
 *
 * Walks the QueryNode tree for `CaseBranch` nodes (Haxe plugin only —
 * other languages would need a different node kind). For each
 * CaseBranch, inspects every child except the last (the body stmt) as
 * a pattern slot; emits a hit when a pattern's top-level is
 * `IdentExpr` with the target name, `Call` whose first sub-child is
 * `IdentExpr <target>`, or a recursive `BitOr` (`|`-alternation) of
 * the same shapes.
 */
@:nullSafety(Strict) final class Cases {

	public static function find(target: String, tree: QueryNode, shape: RefShape): Array<CasesHit> {
		final out: Array<CasesHit> = [];
		walk(target, tree, shape, out);
		return out;
	}

	public static function render(file: String, source: String, hits: Array<CasesHit>, flat: Bool = false): String {
		final buf: StringBuf = new StringBuf();
		if (!flat && hits.length > 0) buf.add('$file:\n');
		for (h in hits) {
			final span: Null<Span> = h.span;
			if (span == null) continue;
			final pos: Position = span.lineCol(source);
			buf.add(flat ? '$file:${pos.line}:${pos.col}: ${h.patternKind}\n' : '  ${pos.line}:${pos.col}: ${h.patternKind}\n');
		}
		return buf.toString();
	}

	private static function walk(target: String, node: QueryNode, shape: RefShape, out: Array<CasesHit>): Void {
		if (node.kind == 'CaseBranch') {
			final kids: Array<QueryNode> = node.children;
			// Patterns are all children except the LAST (which is the body
			// statement). Multi-pattern `case A, B:` parses as
			// `CaseBranch(A, B, body)`; alternation `case A | B:` parses
			// as `CaseBranch(BitOr(A, B), body)` — both shapes covered
			// by `matchPattern` recursion.
			final patternCount: Int = kids.length > 0 ? kids.length - 1 : 0;
			for (i in 0...patternCount) {
				final pat: QueryNode = kids[i];
				if (!matchPattern(target, pat, shape)) continue;
				out.push(new CasesHit(node, (pat.span: Null<Span>), pat.kind));
				break;
			}
		}
		for (c in node.children) walk(target, c, shape, out);
	}

	private static function matchPattern(target: String, pat: QueryNode, shape: RefShape): Bool {
		// The whole-pattern wildcard is its own childless node; it answers to the wildcard's spelling.
		if (CasePatterns.isWildcard(pat, shape)) return target == shape.wildcardPatternName;
		return switch pat.kind {
			case 'IdentExpr': pat.name == target;
			case 'Call':
				final kids: Array<QueryNode> = pat.children;
				kids.length > 0 && kids[0].kind == 'IdentExpr' && kids[0].name == target;
			case 'BitOr':
				final kids: Array<QueryNode> = pat.children;
				kids.length >= 2 && (matchPattern(target, kids[0], shape) || matchPattern(target, kids[1], shape));
			case 'Plain':
				// Slice 34: every `case <expr>:` (other than `case var X:`) is
				// wrapped in `HxCasePatternBody.Plain(expr:HxExpr)` — the inner
				// `IdentExpr`/`Call`/`BitOr` we care about lives one child
				// deeper. Without this arm, `cases <Ctor>` returned 0 hits on
				// every post-Slice-34 Haxe source (the killer-use-case for
				// "added a new enum ctor → audit all exhaustive switches").
				final kids: Array<QueryNode> = pat.children;
				kids.length > 0 && matchPattern(target, kids[0], shape);
			case 'Capture':
				// Slice 34: `case var X:` — `HxCasePatternBody.Capture(name)`
				// carries an `HxVarNameLit` child, never matches an enum ctor.
				// Explicit `false` documents the design (vs falling through
				// the default arm and looking like an oversight).
				false;
			case _: false;
		};
	}

}
