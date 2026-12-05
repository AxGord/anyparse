package anyparse.grammar.haxe.query;

import anyparse.query.Constructs;
import anyparse.query.GrammarPlugin;
import haxe.Exception;

using anyparse.util.Arrays;

/**
 * The one answer to "which text is the head of a catch clause": what follows the clause's keyword, from its opening token to
 * its closing one. It is read off a statement the writer laid out, and a head is accepted only when the grammar reads the
 * text, put where a clause's head stands, as exactly that head.
 */
@:nullSafety(Strict) final class HaxeCatchHead {

	/** The text ahead of a head that makes it the head of a clause of a whole file. */
	public static final BEFORE: String = 'class _C { static function _f() { try {} catch ';

	/** The text after a head that closes the clause and the file. */
	public static final AFTER: String = ' {} } }';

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
		final tokens: Array<Span> = first == null ? [] : tokensOfClause(first);
		final base: Int = first?.span?.from ?? -1;
		return base < 0 || tokens.length < 3 ? null : written.substring(tokens[1].from - base, tokens[tokens.length - 1].to - base);
	}

	/** `text` as a catch head when it is exactly what follows the keyword of the one clause its host holds. */
	public function built(text: String): Null<Built> {
		final tree: Null<QueryNode> = try _plugin.parseFile(BEFORE + text + AFTER) catch (exception: Exception) null;
		final tokens: Array<Span> = tree == null ? [] : tokensOfClause(tree);
		final start: Int = BEFORE.length;
		return tokens.length >= 3 && tokens[1].from == start && tokens[tokens.length - 1].to == start + text.length
			? new Built(text, CatchHead)
			: null;
	}

	private function tokensOfClause(node: QueryNode): Array<Span> {
		final kind: Null<String> = _plugin.refShape().catchClauseKind;
		final clause: Null<QueryNode> = kind == null ? null : firstOf(node, kind);
		return clause?.tokenSpans() ?? [];
	}

	private static function firstOf(node: QueryNode, kind: String): Null<QueryNode> {
		return node.kind == kind ? node : node.children.findMap(child -> firstOf(child, kind));
	}

}
