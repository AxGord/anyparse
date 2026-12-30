package anyparse.query;

import anyparse.query.CondDirectives;
import anyparse.query.CondValue;
import anyparse.query.GrammarPlugin.RefShape;
import anyparse.query.LexicalRegions.LexRegion;
import anyparse.runtime.Span;

using Lambda;

/**
 * What `CondRegionLiveness.branchStep` answers about one conditional-compilation branch: `live`
 * is three-valued — true when the branch is provably taken, false when provably not, null when
 * some flag outside the define set decides — and `guard` is the same three-valued answer to "is
 * every branch up to and including this one refuted", which is exactly what the NEXT branch of
 * the region needs to know.
 */
typedef CondBranchStep = { final live: Null<Bool>; final guard: Null<Bool>; };

/**
 * What a CALLER asserts about a define set: `defined` names the flags it proved set, `undefined`
 * the flags it proved absent. The second half is never derived from a compiler's `Defines:` line
 * — only an operator asking "resolve this file as if X were not defined" can supply it.
 */
typedef DefineFacts = {

	final defined: Array<String>;
	final undefined: Array<String>;

	/**
	 * The value each define it names carries for every file, where the caller proved it (`ReachDefinesProbe`): a
	 * comparison of such a value is decided as the compiler decides it (`CondValues`). A defined flag with no value here
	 * is set to a value nobody knows: true, and of no known order.
	 */
	@:optional
	final values: Null<Map<String, String>>;

};

private typedef Frame = {
	final open: String;
	var branch: String;
	var live: Null<Bool>;
	var elseGuard: Null<Bool>;
}

/**
 * Whether a byte offset in a source file sits in code the compiler PROVABLY compiled,
 * given the defines one compile ran under — the REGION half of the coverage question
 * `OracleCoverage` answers per FILE.
 *
 * ## Why a file's `Parsed` line is not enough
 *
 * A conditional-compilation branch the defines exclude is skipped at lex time, so the
 * file still earns its `Parsed <path>` line while that branch is typechecked by
 * NOTHING. With a js-targeting oracle, a `final _planted: Int = 'not an int';` planted in
 * a native-sys `#elseif sys` branch leaves `haxe <hxml> --no-output` at exit 0, while the
 * identical line in the `#if nodejs` branch above it fails with `String should be Int`.
 * Same file, same compile, opposite answers — and a file-level coverage answer says TRUE
 * for both, while `OracleCoverage.uncovered` grants the first offset and declines the
 * second by name.
 *
 * ## The answer is THREE-valued, and only one direction is ever asserted
 *
 * `evaluate` reads a define set that is POSITIVE-ONLY: a name the compiler listed IS
 * defined, a name it did not list is UNKNOWN — never false. The compiler prints its
 * `Defines:` line before init macros run, and a `--macro define('nodejs')` (which is how
 * hxnodejs defines `nodejs`) lands after it, so absence from the list is not evidence.
 * `!flag` is therefore never provably TRUE for an unlisted flag, `#if sys` on a js
 * compile is UNKNOWN rather than dead, and every unknown answer costs a decline rather
 * than a wrong permission. A comparison (`haxe_ver >= 4.0`) is unknown for the same
 * reason one level down: the set carries names, not values. Where a caller proved a define's
 * value (`DefineFacts.values`) the comparison is decided as the compiler decides it
 * (`CondValues`), and nothing else changes.
 *
 * What IS provable, and what closes the hole above: `#else` after an `#if` whose flag
 * the compiler listed is provably DEAD, because exactly one branch of a region is live.
 *
 * A name a CALLER asserts is undefined is the one exception, and it is
 * opt-in: `evaluateFacts` takes a `DefineFacts` whose `undefined` list makes such a flag
 * provably FALSE. That list can only come from an operator — `apq resolve-define
 * --undefined X` states the hypothesis and signs for it — never from absence in the
 * `Defines:` line a compile prints, which is the unsound reading above. `evaluate` itself
 * stays positive-only: a thin wrapper passing an EMPTY `undefined` list, so every coverage
 * answer derived from it is unchanged.
 *
 * ## Grammar-agnostic
 *
 * The directive vocabulary comes from `RefShape.conditionalIfKeyword` /
 * `conditionalElseKeywords` / `conditionalEndKeyword` through `CondDirectives`, the
 * shared reader — so a grammar declaring no opener scans to nothing and every offset is
 * live by construction. The condition VALUE is read by `RefShape.conditionExpr` into a
 * `CondExpr`, and only that tree is evaluated here.
 * Pure: no filesystem, no process.
 */
@:nullSafety(Strict) final class CondRegionLiveness {

	/**
	 * The innermost-enclosing region description of the first byte of `spans` that is NOT
	 * provably compiled under `defines`, or null when every byte of every span is — which
	 * includes the common case of a source with no conditional region at all.
	 *
	 * SPANS rather than points, because liveness is decided by the whole rewritten range: an
	 * edit whose two ENDS are in live code can still rewrite the interior of a branch nothing
	 * compiles. `probePoints` turns each span into the offsets that decide it.
	 *
	 * The description is the region's own directive text, ready to quote in a decline:
	 * `` `#if sys` `` for a first branch, `` `#else` of `#if nodejs` `` for a later one.
	 * The OUTERMOST unproven frame is reported when several nest, because an outer branch
	 * that is dead makes every question about its interior moot.
	 */
	public static function unproven(
		source: String, shape: RefShape, spans: Array<Span>, defines: Array<String>, regions: Array<LexRegion>
	): Null<String> {
		return unprovenUnder(source, shape, spans, { defined: defines, undefined: [] }, regions);
	}

	/** `unproven` under facts a caller states in both directions: a flag in `facts.undefined` is provably not set. */
	public static function unprovenUnder(
		source: String, shape: RefShape, spans: Array<Span>, facts: DefineFacts, regions: Array<LexRegion>
	): Null<String> {
		if (spans.length == 0) return null;
		final directives: Array<CondDirective> = CondDirectives.scan(source, shape, () -> regions);
		if (directives.length == 0) return null;
		final sorted: Array<Int> = probePoints(spans, directives);
		sorted.sort(anyparse.util.Compare.compareInt);
		final frames: Array<Frame> = [];
		var next: Int = 0;
		// The three sweeps below differ only in where the frontier sits, so the walk is one
		// closure over the shared cursor rather than three copies of it. `gapOf` is asked ONCE
		// per sweep: the stack cannot change while the cursor advances, so every pending point
		// below the frontier shares one answer.
		inline function answerBelow(limit: Int): Null<String> {
			if (next >= sorted.length || sorted[next] >= limit) return null;
			final gap: Null<String> = gapOf(frames);
			if (gap != null) return gap;
			while (next < sorted.length && sorted[next] < limit) next++;
			return null;
		}
		for (directive in directives) {
			// Answered against the state BEFORE this directive: an offset preceding it belongs
			// to whatever branch was open, and the directive is what ends that branch.
			final before: Null<String> = answerBelow(directive.span.from);
			if (before != null) return before;
			apply(frames, source, directive, shape, facts);
			// A point landing INSIDE a directive's own span is not code, so nothing about it is
			// being verified; it is read as the state the directive leaves behind. `probePoints`
			// never produces one — it takes `directive.span.to`, which is past the directive —
			// so this sweep exists for the boundary case where an edit STARTS on a directive.
			final inside: Null<String> = answerBelow(directive.span.to);
			if (inside != null) return inside;
		}
		return answerBelow(sorted[sorted.length - 1] + 1);
	}

	/**
	 * The byte ranges of `source` that are PROVABLY not compiled under EVERY one of `configurations` — each a define
	 * set stated in both directions (`DefineFacts`). A range between two directives is dead under one configuration
	 * when some enclosing branch is provably not taken (`branchStep` answers false); an unknown answer keeps it live.
	 * The answer is the intersection over the configurations, so a range any of them may compile stays live, and no
	 * configuration at all proves nothing dead. The directives themselves are not code and are never reported.
	 *
	 * The mirror of `unproven`, for the opposite consumer: an analysis that may SKIP what no build compiles.
	 */
	public static function deadSpans(
		source: String, shape: RefShape, configurations: Array<DefineFacts>, regions: Array<LexRegion>
	): Array<Span> {
		if (configurations.length == 0) return [];
		final directives: Array<CondDirective> = CondDirectives.scan(source, shape, () -> regions);
		if (directives.length == 0) return [];
		var common: Null<Array<Span>> = null;
		for (facts in configurations) {
			final frames: Array<Frame> = [];
			final dead: Array<Span> = [];
			for (i => directive in directives) {
				apply(frames, source, directive, shape, facts);
				final from: Int = directive.span.to;
				final to: Int = i + 1 < directives.length ? directives[i + 1].span.from : source.length;
				if (to > from && frames.exists(f -> f.live == false)) dead.push(new Span(from, to));
			}
			final held: Null<Array<Span>> = common;
			common = held == null ? dead : intersect(held, dead);
		}
		return common ?? [];
	}

	/**
	 * The byte ranges of `source` compiled in no build that leaves `flag` unset: the dead ranges of that one
	 * configuration, with a range and the next joined when only a directive lies between them — a type nested in
	 * `#if flag` stays one range across the directives of an inner `#if`. A condition that merely MENTIONS `flag`
	 * (`flag || x`) keeps its range live, so a range listed here is compiled only where `flag` is set.
	 */
	public static function deadWithout(source: String, shape: RefShape, flag: String, regions: Array<LexRegion>): Array<Span> {
		final dead: Array<Span> = deadSpans(source, shape, [{ defined: [], undefined: [flag] }], regions);
		if (dead.length < 2) return dead;
		final directives: Array<Span> = CondDirectives.scan(source, shape, () -> regions).map(d -> d.span);
		final joined: Array<Span> = [dead[0]];
		for (i in 1...dead.length) {
			final last: Span = joined[joined.length - 1];
			final next: Span = dead[i];
			if (directives.exists(d -> d.from == last.to && d.to == next.from))
				joined[joined.length - 1] = new Span(last.from, next.to);
			else
				joined.push(next);
		}
		return joined;
	}

	/**
	 * Three-valued evaluation of one conditional-compilation condition against a
	 * positive-only define set: true when the condition provably HOLDS, false when it
	 * provably does not, and null for everything else — an unlisted flag, a comparison, or a
	 * condition `shape.conditionExpr` does not read.
	 *
	 * The grammar's reader turns the text into a `CondExpr`, and that tree is what is evaluated, so the
	 * meaning of a condition is the same for every grammar. A flag in `defines` is TRUE and a flag outside it is
	 * UNKNOWN, so no amount of nesting can turn absence into a proof — which is the one
	 * property that makes a permission derived from this sound.
	 */
	public static function evaluate(condition: String, shape: RefShape, defines: Array<String>): Null<Bool> {
		return evaluateFacts(condition, shape, { defined: defines, undefined: [] });
	}

	/**
	 * `evaluate` against a define set a CALLER states in both directions: a flag in
	 * `facts.defined` is true, a flag in `facts.undefined` is false, and everything else is
	 * unknown exactly as before.
	 *
	 * The negative half is what a write op needs and a coverage question must never have.
	 * `apq resolve-define --undefined X` asks "fold this file as if X were not defined", which
	 * makes absence an ASSERTION the operator signed for rather than something read off a
	 * compiler's output — and only then may `!X` come out true.
	 */
	public static function evaluateFacts(condition: String, shape: RefShape, facts: DefineFacts): Null<Bool> {
		final read: Null<(condition: String) -> Null<CondExpr>> = shape.conditionExpr;
		final tree: Null<CondExpr> = read == null ? null : read(condition);
		return tree == null ? null : CondValues.truth(valueOf(tree, facts));
	}

	/**
	 * The liveness of one conditional branch whose condition evaluates to `value`, together with the
	 * guard it leaves for its later siblings, given the guard its earlier siblings left.
	 *
	 * One step for all three keywords, which is why it is a function rather than three copies of the
	 * same Kleene arithmetic: an opener is `branchStep(true, value)`, an `#elseif` is
	 * `branchStep(guard, value)`, and a final `#else` is `branchStep(guard, true)` — it is taken
	 * exactly when every earlier branch is refuted, and leaves nothing behind it. `apply` folds it
	 * over the open-region stack for the coverage question above; `CondQuery` folds the same step over
	 * one region's directives for the report `apq cond` prints, so the two cannot disagree about which
	 * branch a define selects.
	 */
	public static function branchStep(guard: Null<Bool>, value: Null<Bool>): CondBranchStep {
		return { live: andOf(guard, value), guard: andOf(guard, notOf(value)) };
	}

	/**
	 * One directive's condition evaluated by `evaluateFacts`, or unknown when it carries none the reader could delimit.
	 */
	public static function conditionValueFacts(source: String, directive: CondDirective, shape: RefShape, facts: DefineFacts): Null<Bool> {
		final span: Null<Span> = directive.condition;
		return span == null ? null : evaluateFacts(source.substring(span.from, span.to), shape, facts);
	}

	/**
	 * The defines every build that compiles the position `at` of `source` agrees on — the one answer to "what does the `#if`
	 * around this position prove": each enclosing branch's own condition holds and those of the branches before it do not. A
	 * flag alone, a negation, a conjunction that holds and a disjunction that does not are taken apart; anything else (a
	 * comparison, a disjunction that holds) proves nothing here.
	 */
	public static function provenAt(source: String, shape: RefShape, at: Int, regions: Array<LexRegion>): DefineFacts {
		final chains: Array<Array<{ condition: Null<Span>, holds: Bool }>> = [];
		for (directive in CondDirectives.scan(source, shape, () -> regions)) {
			if (directive.span.from > at) break;
			if (directive.keyword == shape.conditionalEndKeyword) {
				chains.pop();
				continue;
			}
			final own: { condition: Null<Span>, holds: Bool } = { condition: directive.condition, holds: true };
			final chain: Array<{ condition: Null<Span>, holds: Bool }> = directive.keyword == shape.conditionalIfKeyword
				? [] : (chains.pop() ?? []).map(link -> { condition: link.condition, holds: false });
			chains.push(chain.concat([own]));
		}
		final facts: DefineFacts = { defined: [], undefined: [] };
		final read: Null<(condition: String) -> Null<CondExpr>> = shape.conditionExpr;
		if (read != null) for (chain in chains) for (link in chain) {
			final condition: Null<Span> = link.condition;
			final tree: Null<CondExpr> = condition == null ? null : read(source.substring(condition.from, condition.to));
			if (tree != null) prove(tree, link.holds, facts);
		}
		return facts;
	}

	/** Three-valued negation: an unknown operand stays unknown. */
	private static inline function notOf(value: Null<Bool>): Null<Bool> {
		return value == null ? null : !value;
	}

	/**
	 * The offsets that decide whether every byte of `spans` is live.
	 *
	 * Liveness is piecewise constant — only a directive can change it — so a span is fully
	 * decided by its own start plus one point inside each region it goes on to CROSS. Sampling
	 * the two ENDS instead, which is what the callers used to do, grants an edit that straddles
	 * a whole `#if … #else … #end`: both ends are in live code, the rewritten interior is in a
	 * branch nothing compiles, and the typecheck afterwards cannot object. That is the same
	 * vacuity this class exists to refuse, one level up.
	 */
	private static function probePoints(spans: Array<Span>, directives: Array<CondDirective>): Array<Int> {
		final points: Array<Int> = [];
		for (span in spans) {
			points.push(span.from);
			// `span.to` is EXCLUSIVE, so a directive starting exactly there is outside the edit;
			// and the point taken is just past the directive, which is inside the branch it opens.
			for (directive in directives) if (directive.span.from > span.from && directive.span.from < span.to)
				points.push(directive.span.to);
		}
		return points;
	}

	/** The ranges both sorted, disjoint `a` and `b` cover. */
	private static function intersect(a: Array<Span>, b: Array<Span>): Array<Span> {
		final out: Array<Span> = [];
		var i: Int = 0;
		var j: Int = 0;
		while (i < a.length && j < b.length) {
			final from: Int = a[i].from > b[j].from ? a[i].from : b[j].from;
			final to: Int = a[i].to < b[j].to ? a[i].to : b[j].to;
			if (from < to) out.push(new Span(from, to));
			if (a[i].to < b[j].to)
				i++
			else
				j++;
		}
		return out;
	}

	/** Three-valued conjunction: false wins over unknown, and true needs BOTH proved. */
	private static function andOf(left: Null<Bool>, right: Null<Bool>): Null<Bool> {
		if ((left != null && !left) || (right != null && !right)) return false;
		return left != null && left && right != null && right ? true : null;
	}

	/** Three-valued disjunction: true wins over unknown, and false needs BOTH refuted. */
	private static function orOf(left: Null<Bool>, right: Null<Bool>): Null<Bool> {
		if ((left != null && left) || (right != null && right)) return true;
		return left != null && !left && right != null && !right ? false : null;
	}

	/** The outermost open branch that is not proved live, described for a decline, or null when every one of them is. */
	private static function gapOf(frames: Array<Frame>): Null<String> {
		for (frame in frames) {
			final live: Null<Bool> = frame.live;
			if (live == null || !live) return frame.branch == frame.open ? '`${frame.open}`' : '`${frame.branch}` of `${frame.open}`';
		}
		return null;
	}

	/**
	 * Fold one directive into the open-region stack. An `#end` closes the innermost region,
	 * an opener pushes a new one, and a branch keyword re-decides the innermost one's
	 * liveness against the guard its earlier branches left.
	 *
	 * A stray branch or closer with no open region is IGNORED rather than treated as an
	 * error: this reads sources the grammar may not even parse, and a lone `#end` must not
	 * make the rest of the file answer differently from the rest of the region.
	 */
	private static function apply(
		frames: Array<Frame>, source: String, directive: CondDirective, shape: RefShape, facts: DefineFacts
	): Void {
		final text: String = CondDirectives.text(source, directive);
		if (directive.keyword == shape.conditionalEndKeyword) {
			if (frames.length > 0) frames.pop();
			return;
		}
		if (directive.keyword == shape.conditionalIfKeyword) {
			final step: CondBranchStep = branchStep(true, conditionValueFacts(source, directive, shape, facts));
			frames.push({
				open: text,
				branch: text,
				live: step.live,
				elseGuard: step.guard
			});
			return;
		}
		if (frames.length == 0) return;
		final frame: Frame = frames[frames.length - 1];
		frame.branch = text;
		// Decided by the KEYWORD, never by a null condition span. `CondDirective.condition` is
		// null for two different facts — a keyword that takes none (`#else`) and a
		// condition-bearing keyword whose tail the reader could not delimit (`#elseif (` with the
		// condition continuing on the next line, which parses) — and reading the second as the
		// first declares that branch live whenever the opener is provably false, granting a
		// region the compiler compiles only under a condition nobody read.
		final ifKeyword: Null<String> = shape.conditionalIfKeyword;
		if (ifKeyword == null || !CondDirectives.takesCondition(directive.keyword, ifKeyword, shape.conditionalEndKeyword)) {
			// The final `#else`: live exactly when every earlier branch is refuted, and nothing
			// can follow it.
			final elseStep: CondBranchStep = branchStep(frame.elseGuard, true);
			frame.live = elseStep.live;
			frame.elseGuard = elseStep.guard;
			return;
		}
		// Unknown when the condition could not be delimited, which `conditionValueFacts` answers for a
		// null span — the conservative half of the pair above.
		final step: CondBranchStep = branchStep(frame.elseGuard, conditionValueFacts(source, directive, shape, facts));
		frame.live = step.live;
		frame.elseGuard = step.guard;
	}

	/**
	 * The value of the define `flag` under `facts`. The one asymmetry `evaluate` rests on: a listed flag is PROVED set, an
	 * unlisted one is unknown — reading absence as undefined would let `#if !nothing_special` claim a region the compiler
	 * may never have compiled. A flag the CALLER put in `facts.undefined` is the one way to get an undefined define, and no
	 * compile output can produce that list. A set flag's value is known only where `facts.values` holds it.
	 */
	private static function flagValue(flag: String, facts: DefineFacts): Null<CondValue> {
		final value: Null<String> = facts.values?.get(flag);
		return if (value != null)
			Text(value);
		else if (facts.defined.contains(flag))
			Set;
		else if (facts.undefined.contains(flag))
			Undefined;
		else
			null;
	}

	/** A three-valued truth as a value: a boolean, or unknown. */
	private static function truthOf(value: Null<Bool>): Null<CondValue> {
		return value == null ? null : Truth(value);
	}

	/**
	 * The value of a parsed condition, decided as the compiler decides it (`CondValues`): an operand a define set cannot
	 * decide is unknown, and so is whatever depends on it. `&&` and `||` are three-valued, so one refuted or proved
	 * operand still decides them.
	 */
	private static function valueOf(tree: CondExpr, facts: DefineFacts): Null<CondValue> {
		final value: CondExpr -> Null<CondValue> = operand -> valueOf(operand, facts);
		final truth: CondExpr -> Null<Bool> = operand -> CondValues.truth(valueOf(operand, facts));
		return switch tree {
			case Version(content): versionOf(content);
			case Text(content): CondValues.text(content);
			case Flag(name): flagValue(name, facts);
			case Number(text): CondValues.number(text);
			case Not(operand): truthOf(notOf(truth(operand)));
			case Compare(op, left, right): CondValues.compare(op, value(left), value(right));
			case And(left, right): truthOf(andOf(truth(left), truth(right)));
			case Or(left, right): truthOf(orOf(truth(left), truth(right)));
		};
	}

	/**
	 * The version a version literal's content names; an escape inside it is no version the compiler reads raw.
	 */
	private static function versionOf(content: String): Null<CondValue> {
		return content.indexOf('\\') >= 0 ? null : CondValues.version(content);
	}

	/** Add to `facts` the flags that `tree` being true (`holds`) or false decides. */
	private static function prove(tree: CondExpr, holds: Bool, facts: DefineFacts): Void {
		switch tree {
			case Flag(name):
				(holds ? facts.defined : facts.undefined).push(name);
			case Not(operand):
				prove(operand, !holds, facts);
			case And(left, right) if (holds):
				prove(left, true, facts);
				prove(right, true, facts);
			case Or(left, right) if (!holds):
				prove(left, false, facts);
				prove(right, false, facts);
			case _:
		}
	}

}
