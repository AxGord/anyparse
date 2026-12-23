package anyparse.query;

import anyparse.query.GrammarPlugin.LayoutMetrics;
import anyparse.query.GrammarPlugin.MemberGapPolicy;

/**
 * What a run already knows of its grammar's writer, per writer configuration: the one answer to "is this text already known
 * to be the writer's fixed point", and the layout facts a check asks per file.
 *
 * Run-scoped, like every cache of the plugin that holds it, and keyed by content and configuration, so an answer is never
 * stale. The fixed points pay because every edit of a file starts by asking whether its text is one, and a `--fix` run edits
 * one text many times.
 */
@:nullSafety(Strict) final class WriterMemo {

	/** Texts laid out through `written` — none for one already known to be a fixed point. */
	public var passes(default, null): Int = 0;

	private final _fixedPoints: Map<String, Map<String, Bool>> = [];

	// Values may be null (a writer-less grammar), so reads go through `exists`.
	private final _metrics: Map<String, Null<LayoutMetrics>> = [];
	private final _gapPolicies: Map<String, Null<MemberGapPolicy>> = [];

	public function new() {}

	/**
	 * `measure`'s answer for `optsJson`, asked once: a width-aware check asks per FILE, and a run over one project resolves the
	 * same configuration for every file in it.
	 */
	public inline function layoutMetrics(optsJson: Null<String>, measure: (Null<String>) -> Null<LayoutMetrics>): Null<LayoutMetrics> {
		return memoised(_metrics, optsJson, measure);
	}

	/** `read`'s answer for `optsJson`, asked once, as `layoutMetrics` is. */
	public inline function memberGapPolicy(optsJson: Null<String>, read: (Null<String>) -> Null<MemberGapPolicy>): Null<MemberGapPolicy> {
		return memoised(_gapPolicies, optsJson, read);
	}

	/** What the writer makes of `source`: `source` itself when it is known to be a fixed point, else the answer of `write`. */
	public function written(source: String, optsJson: Null<String>, write: () -> Null<String>): Null<String> {
		if (_fixedPoints[keyOf(optsJson)]?.exists(source) == true) return source;
		passes++;
		final text: Null<String> = write();
		if (text == source) noteFixedPoint(source, optsJson);
		return text;
	}

	/** Records that the writer hands `text` back unchanged under `optsJson`. */
	public function noteFixedPoint(text: String, optsJson: Null<String>): Void {
		final key: String = keyOf(optsJson);
		final known: Map<String, Bool> = _fixedPoints[key] ?? [];
		known[text] = true;
		_fixedPoints[key] = known;
	}

	/** Forgets every text that is not a key of `keep`. */
	public function retainTexts(keep: Map<String, Bool>): Void {
		for (known in _fixedPoints) for (text in [ for (text in known.keys()) if (!keep.exists(text)) text ]) known.remove(text);
	}

	private static function memoised<T>(cache: Map<String, Null<T>>, optsJson: Null<String>, ask: (Null<String>) -> Null<T>): Null<T> {
		final key: String = keyOf(optsJson);
		if (!cache.exists(key)) cache[key] = ask(FormatConfigDiscovery.normalize(optsJson));
		return cache[key];
	}

	/**
	 * A BLANK payload keys as NO CONFIG — the reading every hop agrees on (`FormatConfigDiscovery.normalize`), since a 0-byte
	 * `hxformat.json` states no settings — so the two spellings share ONE entry. The prefix keeps a JSON payload off the
	 * no-config key.
	 */
	private static function keyOf(optsJson: Null<String>): String {
		final stated: Null<String> = FormatConfigDiscovery.normalize(optsJson);
		return stated == null ? 'none' : 'json:$stated';
	}

}
