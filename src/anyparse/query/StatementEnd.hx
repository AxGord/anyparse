package anyparse.query;

import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.TokenSpans.TokenSpan;
import anyparse.runtime.SortedOffsets;
import anyparse.runtime.Span;

/**
 * The one answer to "which statements must close on a token of their own, and which of them lack one": a statement of a
 * list closes on the grammar's terminator or on the brace that needs none after it (`RefShape.exprEndingCloser`). The
 * grammar reads a statement that lacks both, which the language refuses, so a parse never says it; the tokens do, those
 * of a comment aside. Built for one source.
 */
@:nullSafety(Strict) final class StatementEnd {

	/** The token that closes any statement, empty in a grammar without one. */
	public final terminator: String;

	private final _source: String;
	private final _shape: RefShape;

	/** The nodes every child of which is a statement (`ControlFlowSupport.blockKinds`). */
	private final _lists: Array<String>;

	private final _arms: Array<String>;

	/** The tokens of the code, by their start. */
	private final _tokens: Map<Int, TokenSpan>;

	/** The starts of `_tokens`, ascending. */
	private final _starts: Array<Int>;

	public function new(source: String, plugin: GrammarPlugin) {
		_source = source;
		_shape = plugin.refShape();
		terminator = _shape.statementTerminator ?? '';
		_lists = plugin.controlFlowSupport()?.blockKinds() ?? [];
		_arms = ShapeVocab.switchArmKinds(_shape);
		final comments: Map<Int, Bool> = [
			for (comment in SourceComments.collectCommentTokens(plugin.lexicalRegions(source))) comment.from => true
		];
		final code: Array<TokenSpan> = plugin.tokenSpans(source, 0, source.length).filter(token -> !comments.exists(token.from));
		_tokens = [ for (token in code) token.from => token ];
		_starts = code.map(token -> token.from);
	}

	/** Whether the code of `span` ends in a token that closes a statement. */
	public function closes(span: Span): Bool {
		return closing(lastToken(span));
	}

	/** Whether the code of `a` and the code of `b` end in the same token. */
	public function endTogether(a: Span, b: Span): Bool {
		final last: Int = lastStart(a);
		return last >= 0 && last == lastStart(b);
	}

	/**
	 * The statements under `tree` that must close on a token of their own: those of a block and of a switch arm, and the
	 * expression body of a declared function. A branch of an `if` is none: the token that ends the whole `if` closes it. Nor
	 * is a statement of a conditional-compilation region a terminator follows, which closes it; reification is not walked.
	 */
	public function statements(tree: QueryNode): Array<QueryNode> {
		final out: Array<QueryNode> = [];
		collect(tree, false, out);
		return out;
	}

	/**
	 * The `statements` under `tree` with nothing that closes them. One that ends in a region is not judged; the region's
	 * branches are only when it stands in a statement list itself, not as the branch of an `if` or the body of a loop. Nor is
	 * one in a hole of an interpolating literal judged, which is one token with its literal.
	 */
	public function open(tree: QueryNode): Array<QueryNode> {
		return terminator == '' ? [] : statements(tree).filter(node -> {
			final span: Null<Span> = node.span;
			final last: Null<String> = span == null ? null : lastToken(span);
			last != null && !closing(last) && last != _shape.conditionalEndKeyword;
		});
	}

	private inline function lastStart(span: Span): Int {
		return SortedOffsets.lastIn(_starts, span.from, span.to);
	}

	/** Push to `out` the statements under `node`; `run` when `node`, a region, holds statements that close themselves. */
	private function collect(node: QueryNode, run: Bool, out: Array<QueryNode>): Void {
		final first: Int = firstStatement(node, run);
		final opaque: Array<String> = _shape.opaqueKinds ?? [];
		for (i => kid in node.children) if (!opaque.contains(kid.kind)) {
			final stands: Bool = i >= first || declaredBody(kid, node);
			final region: Bool = kid.kind == _shape.conditionalMemberKind;
			if (stands && !region) out.push(kid);
			collect(kid, stands && region && !terminatedAfter(kid), out);
		}
	}

	/** The index of the first child of `node` that is a statement of a list; past the last one when none is. */
	private function firstStatement(node: QueryNode, run: Bool): Int {
		return if (run || _lists.contains(node.kind))
			0
		else if (_arms.contains(node.kind))
			CasePatterns.bodyStart(node, _shape)
		else
			node.children.length;
	}

	/** Whether `node` is the expression that is the whole body of `parent`, a declared function and no function value. */
	private function declaredBody(node: QueryNode, parent: QueryNode): Bool {
		return (_shape.expressionBodyKinds ?? []).contains(node.kind) && (_shape.functionKinds ?? []).contains(parent.kind);
	}

	/** Whether the first token after `region` is the terminator, which closes the last statement of each of its branches. */
	private function terminatedAfter(region: QueryNode): Bool {
		final span: Null<Span> = region.span;
		return span != null && textAt(SortedOffsets.firstIn(_starts, span.to, _source.length)) == terminator;
	}

	/** Whether the token `text` closes a statement: the terminator, or the brace that needs none after it. */
	private function closing(text: Null<String>): Bool {
		return text != null && (text == terminator || text == _shape.exprEndingCloser);
	}

	private function lastToken(span: Span): Null<String> {
		return textAt(lastStart(span));
	}

	/** The text of the token starting at `from`, null when none does. */
	private function textAt(from: Int): Null<String> {
		final token: Null<TokenSpan> = _tokens[from];
		return token == null ? null : _source.substring(token.from, token.to);
	}

}
