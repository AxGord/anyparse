package dev;

using Lambda;
using StringTools;

/** One `APQ_TEST` token: the class substring it selects, and which slice of that class's tests it runs. */
typedef ShardToken = {

	cls: String,
	part: Int,
	parts: Int,

	/** A fixture identity or substring; null for a class token. */
	test: Null<String>,

	?exact: Bool

};

/**
 * The `APQ_TEST` token grammar `ShardPlan` writes and `RunTests` reads: a bare class substring runs every test of each
 * class it selects, and `<class>#<i>/<k>` runs the `i`-th of `k` slices of them.
 *
 * A slice exists because one class can outweigh a whole shard. `unit.query.MemberReachFactsTest` costs a large share of
 * the whole suite — its fixtures each compile twice — so with whole classes as the unit no plan finishes before that
 * one process does, and the other shards idle while it runs. Slice `i` of `k` is every test name whose index in the
 * SORTED name list is `i` modulo `k`: a pure function of the name list, so the `k` slices are disjoint and cover the
 * class whatever order the runner lists the names in.
 *
 * A `test:<text>` token selects the tests whose `<fq.Class>.<method>` contains `<text>` — the substring rule
 * `dev mutation-verdict` matches an expectation against a failure name with, so a run filtered by an arm's expectations
 * runs exactly the tests that can answer them (`tools/mutation-check.sh --killer-first`).
 */
@:nullSafety(Strict) final class ShardFilter {

	/** The variable that ends a run at its first test that does not pass, its classes taken in the order of the tokens (`rank`). */
	public static final FAIL_FAST_VAR: String = 'APQ_TEST_FAIL_FAST';

	/** Separates a token's class substring from its slice. */
	private static final SLICE_MARK: String = '#';

	private static final SLICE_SEPARATOR: String = '/';

	/** Leads a token that names tests rather than a class: `test:<substring of fq.Class.method>`. */
	private static final TEST_MARK: String = 'test:';

	private static final EXACT_TEST_MARK: String = 'test-exact:';

	/** The token running slice `part` of `parts` of `cls`, or `cls` itself for a whole class. */
	public static function render(cls: String, part: Int, parts: Int): String {
		return parts == 1 ? cls : '$cls$SLICE_MARK$part$SLICE_SEPARATOR$parts';
	}

	/** The token `raw` read back; throws on a slice that is not two integers `0 <= i < k`. */
	public static function parse(raw: String): ShardToken {
		final exact: Bool = raw.startsWith(EXACT_TEST_MARK);
		if (exact || raw.startsWith(TEST_MARK)) return {
			cls: '',
			part: 0,
			parts: 1,
			test: raw.substr(exact ? EXACT_TEST_MARK.length : TEST_MARK.length),
			exact: exact
		};
		final at: Int = raw.indexOf(SLICE_MARK);
		if (at < 0) return {
			cls: raw,
			part: 0,
			parts: 1,
			test: null
		};
		final slice: Array<String> = raw.substr(at + 1).split(SLICE_SEPARATOR);
		final part: Int = slice.length == 2 ? (digits(slice[0]) ?? -1) : -1;
		final parts: Int = slice.length == 2 ? (digits(slice[1]) ?? 0) : 0;
		if (part < 0 || part >= parts) throw 'APQ_TEST token "$raw": a slice is #<i>/<k> with 0 <= i < k';
		return {
			cls: raw.substr(0, at),
			part: part,
			parts: parts,
			test: null
		};
	}

	/**
	 * Which of `names`, the test methods of the class `className`, the tokens `tokens` run: null for every one of them
	 * (a whole-class token selects it), else the union of the slices the tokens
	 * selecting it name and of the tests the `test:` tokens name — empty when none does.
	 */
	public static function selected(className: String, names: Array<String>, tokens: Array<ShardToken>): Null<Array<String>> {
		final sorted: Array<String> = names.copy();
		sorted.sort((a, b) -> if (a < b) -1 else if (a > b) 1 else 0);
		final out: Array<String> = [];
		for (token in tokens) {
			final test: Null<String> = token.test;
			if (test != null) {
				for (name in sorted) {
					final identity: String = '$className.$name';
					final matches: Bool = token.exact == true ? identity == test : identity.indexOf(test) >= 0;
					if (matches && !out.contains(name)) out.push(name);
				}
			} else if (className.indexOf(token.cls) >= 0) {
				if (token.parts == 1) return null;
				for (i in 0...sorted.length) if (i % token.parts == token.part && !out.contains(sorted[i])) out.push(sorted[i]);
			}
		}
		return out;
	}

	/** The token running only the fixture with this fully qualified identity. */
	public static function exactTest(fixture: String): String {
		return '$EXACT_TEST_MARK$fixture';
	}

	/**
	 * The place of the class `className`, whose test methods are `names`, in a run that takes its classes in the order of `tokens`:
	 * the index of the first token that selects any of its tests. The order of the tests inside a class is the runner's own whatever
	 * the tokens say.
	 */
	public static function rank(className: String, names: Array<String>, tokens: Array<ShardToken>): Int {
		return tokens.findIndex(token -> selected(className, names, [token])?.length != 0);
	}

	/** `text` as a non-negative decimal integer, or null. */
	private static function digits(text: String): Null<Int> {
		return new EReg('^[0-9]+$', '').match(text) ? Std.parseInt(text) : null;
	}

}
