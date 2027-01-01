package anyparse.grammar.haxe.query;

import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin;
import anyparse.query.TokenSpans;
import haxe.Exception;

using anyparse.util.Arrays;

/**
 * The one answer to "which text is the head of a catch clause": what follows the clause's keyword, from its opening token to
 * its closing one. It is read off a statement the writer laid out, or at a clause's keyword in a source, and a head is accepted
 * only when the grammar reads the text, put where a clause's head stands, as exactly that head.
 */
@:nullSafety(Strict) final class HaxeCatchHead {

	/** The text ahead of a head that makes it the head of a clause of a whole file. */
	public static final BEFORE: String = 'class _C { static function _f() { try {} catch ';

	/** The text after a head that closes the clause and the file. */
	public static final AFTER: String = ' {} } }';

	/** The token that opens a head. */
	private static final OPEN: String = '(';

	/** The token that closes a head. */
	private static final CLOSE: String = ')';

	/** The token between two segments of a type path. */
	private static final PATH_SEPARATOR: String = '.';

	private final _plugin: GrammarPlugin;
	private final _parseBack: HaxeParseBack;

	public function new(plugin: GrammarPlugin, parseBack: HaxeParseBack) {
		_plugin = plugin;
		_parseBack = parseBack;
	}

	/** The head of the first catch clause of `written`, a statement; null when it holds none or states no head. */
	public function of(written: String): Null<String> {
		final nodes: Null<Array<QueryNode>> = _parseBack.slot(written, Statement);
		final first: Null<QueryNode> = nodes == null || nodes.length != 1 ? null : nodes[0];
		final tokens: Array<Span> = first == null ? [] : clauseIn(first)?.tokenSpans() ?? [];
		final base: Int = first?.span?.from ?? -1;
		return base < 0 || tokens.length < 3 ? null : written.substring(tokens[1].from - base, tokens[tokens.length - 1].to - base);
	}

	/** `text` as a catch head when it is exactly what follows the keyword of the one clause its host holds. */
	public function built(text: String): Null<Built> {
		return headedBy(text) == null ? null : new Built(text, CatchHead);
	}

	/** The type node of the clause whose keyword starts at `at` of `source` (`GrammarPlugin.caughtType`). */
	public function typeAt(source: String, at: Int): Null<QueryNode> {
		final tokens: Array<TokenSpan> = _plugin.tokenSpans(source, at, source.length).slice(1);
		return headEnds(source, tokens).findMap(count -> headedBy(headText(source, tokens.slice(0, count)))?.type);
	}

	/** The clause of the host when `text` is exactly its head, as the grammar reads it; null when it is not. */
	private function headedBy(text: String): Null<QueryNode> {
		final tree: Null<QueryNode> = try _plugin.parseFile(BEFORE + text + AFTER) catch (exception: Exception) null;
		final clause: Null<QueryNode> = tree == null ? null : clauseIn(tree);
		final tokens: Array<Span> = clause?.tokenSpans() ?? [];
		final start: Int = BEFORE.length;
		return tokens.length >= 3 && tokens[1].from == start && tokens[tokens.length - 1].to == start + text.length ? clause : null;
	}

	private function clauseIn(node: QueryNode): Null<QueryNode> {
		final kind: Null<String> = _plugin.refShape().catchClauseKind;
		return kind == null ? null : firstOf(node, kind);
	}

	/**
	 * How many of `tokens` a head that starts at the first of them may take, for the grammar to judge: up to every closing token
	 * as far as the one that balances the opening one. None when the source never balances it, so a head left open costs no parse.
	 */
	private static function headEnds(source: String, tokens: Array<TokenSpan>): Array<Int> {
		final ends: Array<Int> = [];
		var depth: Int = 0;
		for (i => token in tokens) {
			final text: String = source.substring(token.from, token.to);
			if (text == OPEN) {
				depth++;
			} else if (text == CLOSE) {
				ends.push(i + 1);
				if (--depth <= 0) return ends;
			}
		}
		return [];
	}

	/**
	 * The text of `tokens` as `source` lays it out, but with no layout next to a path separator: the grammar's terminal for a
	 * type path takes none, where the language does.
	 */
	private static function headText(source: String, tokens: Array<TokenSpan>): String {
		final texts: Array<String> = TokenSpans.texts(source, tokens);
		return [
			for (i => text in texts)
				i == 0 || text == PATH_SEPARATOR || texts[i - 1] == PATH_SEPARATOR ? text : source.substring(tokens[i - 1].to, tokens[i].to)
		].join('');
	}

	private static function firstOf(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> firstOf(child, kind));
	}

}
