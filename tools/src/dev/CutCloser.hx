package dev;

import anyparse.query.GrammarPlugin;
import anyparse.query.QueryNode;
import anyparse.query.StatementEnd;
import anyparse.runtime.Span;

/**
 * The one answer to "what must a cut write after the value it puts in the place of an expression": a statement a braced
 * value ends needs no terminator, and any other value in the place of that one does. Built for one method.
 */
@:nullSafety(Strict) final class CutCloser {

	private final _ends: StatementEnd;

	/** The method's statements that must close on a token of their own. */
	private final _statements: Array<QueryNode>;

	public function new(source: String, plugin: GrammarPlugin, member: QueryNode) {
		_ends = new StatementEnd(source, plugin);
		_statements = _ends.statements(member);
	}

	/**
	 * The terminator when the innermost statement around `site`, a node under the last of `path`, ends with the code
	 * `replaced`; nothing where the statement goes on past it, to a terminator of its own among the rest.
	 */
	public function after(site: QueryNode, path: Array<QueryNode>, replaced: Null<Span>): String {
		final whole: Null<Span> = path.concat([site]).filter(node -> _statements.contains(node)).pop()?.span;
		return whole != null && replaced != null && _ends.endTogether(whole, replaced) ? _ends.terminator : '';
	}

}
