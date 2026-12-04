package dev;

import anyparse.grammar.json.JsonFormat;
import anyparse.query.LintDiff;
import anyparse.query.format.json.LintFindingDataJson;
import anyparse.query.format.json.LintFindingJson;
import anyparse.util.Compare;
import devkit.Args;
import haxe.Exception;
import sys.FileSystem;
import sys.io.File;

using StringTools;
using Lambda;

/** One scoring bucket — a family, or the whole rule — counted over keys, not findings. */
typedef LintScoreBucket = {

	/** The family, or `LintScore.ALL` for the whole rule. */
	final family: String;

	/** Findings scored. */
	final findings: Int;

	/** Distinct keys among them; `findings - keys` are duplicates of a key already counted. */
	final keys: Int;

	/** Verdict -> keys whose truth entry carries it, in `LintScore.VERDICTS` order. */
	final matched: Map<String, Int>;

	/** Keys no truth entry labels — a finding without `data` among them. */
	final unlabelled: Int;

	/** `real-long` keys over the keys with a known verdict (`unknown` and unlabelled ones aside); null with none. */
	final precision: Null<Float>;

	/** Recall entries (`real-long`, or `recall: true`) of the bucket. */
	final recallEntries: Int;

	/** Those the report still finds. */
	final recallHit: Int;

}

/** A finding key of the report: the key's parts, how many findings carry it, and the file of the first. */
typedef LintScoreKey = {
	final family: String;
	final member: String;
	final subject: String;
	final count: Int;
	final file: String;
}

/** The whole score: the truth's rule and provenance, per-family buckets and the overall one, and the two lists a reader acts on. */
typedef LintScoreResult = {

	final rule: String;
	final project: String;
	final commit: String;

	/** The least severity scored (findings at it or above), `all` for every one. */
	final severity: String;

	/** Findings of the rule the severity left out. */
	final excluded: Int;

	final families: Array<LintScoreBucket>;
	final overall: LintScoreBucket;

	/** Recall entries no finding matches any more — each one fails the run. */
	final lost: Array<LintTruthEntryJson>;

	/** Report keys no truth entry labels, in report order. */
	final unlabelled: Array<LintScoreKey>;

}

/** What one `dev lint-score` run prints and the status it exits with. */
typedef LintScoreRun = {

	/** The score, one stdout line each: the text table, or the JSON document. */
	final lines: Array<String>;

	/** Notes for stderr: the findings of the rule the severity left unscored. */
	final notes: Array<String>;

	/** 0 when every recall entry is still found, 1 when one is lost. */
	final status: Int;

}

/**
 * `dev lint-score` — a rule-agnostic scorer of a lint report against a ground-truth file (`LintTruthJson`), the
 * instrument behind a precision campaign: change the rule, re-run lint, re-score, and see what moved.
 *
 * Findings and truth entries meet by KEY — `(family, function, subject)` of a finding's `data` (`Check.FindingData`) —
 * never by message or line: both move under edits that change no finding, and a chain the rule re-renders through
 * another path is the same finding. Several findings with one key are ONE hit plus duplicates, so a rule reporting one
 * stall at three call sites is not three times as right.
 *
 * precision = `real-long` keys / keys with a known verdict (`unknown` and unlabelled keys aside — a `dup-of`
 * key counts against it, since a duplicate warning is output a reader has to act on too); recall = recall
 * entries hit / recall entries: every `real-long` entry, plus any other marked `recall: true`. A lost recall
 * entry is what the caller's exit status reports: a precision gain that costs one real stall is not a gain.
 *
 * Pure, like `LintDiff`, but for `report`, which reads the two files `main` scores.
 */
@:nullSafety(Strict)
final class LintScore {

	public static inline final USAGE: String = 'usage: dev lint-score --truth <truth.json> <report.json> [--severity error|warning|info|all] '
		+ '[--format text|json] [--limit <n>]';

	/** The bucket name of the whole rule. */
	public static final ALL: String = 'all';

	/** The severity of a score that scores every one. */
	public static final ALL_SEVERITIES: String = 'all';

	/** The verdicts a truth entry may carry, in the order every rendering lists them. */
	public static final VERDICTS: Array<String> = [REAL_LONG, REAL_SHORT, RARE, FALSE, DUP_OF, UNKNOWN];

	/** The kinds of evidence a verdict may rest on. */
	public static final EVIDENCE_KINDS: Array<String> = ['measured', 'test', 'code'];

	/** The verdict a precision counts as right. */
	private static inline final REAL_LONG: String = 'real-long';

	/** A long finding that is short in practice. */
	private static inline final REAL_SHORT: String = 'real-short';

	/** A long finding that is seldom reached. */
	private static inline final RARE: String = 'rare';

	/** A finding that is wrong. */
	private static inline final FALSE: String = 'false';

	/** The verdict a precision leaves out, like an unlabelled key. */
	private static inline final UNKNOWN: String = 'unknown';

	/** The verdict that names the key it duplicates. */
	private static inline final DUP_OF: String = 'dup-of';

	/** A ratio is printed to two decimals. */
	private static inline final RATIO_SCALE: Float = 100;

	/** Unlabelled keys the text listing names unless told otherwise. */
	private static inline final UNLABELLED_LIMIT: Int = 20;

	/** The family of a finding that carries no `data`: it can match no entry. */
	private static final NO_DATA: String = '-';

	/** The least severity a score counts unless told otherwise: warnings and errors, the output a reader acts on. */
	private static final DEFAULT_SEVERITY: String = 'warning';

	/** Read and validate a truth file; throws naming every defect `validate` finds. */
	public static function parseTruth(raw: String): LintTruthJson {
		final truth: LintTruthJson = LintTruthJsonParser.parse(raw);
		final errors: Array<String> = validate(truth);
		if (errors.length > 0) throw new Exception('invalid truth file: ${errors.join('; ')}');
		return truth;
	}

	/**
	 * What the schema cannot refuse: an empty `rule`, `project` or `commit`, an empty key part, a verdict outside `VERDICTS`, a
	 * `real-long` entry marked `recall: false`, a `dup-of` whose `dupOf` is missing, names the entry itself or names no entry
	 * (`dupKeyOf` spells it), a `dupOf` on another verdict, evidence of an unknown kind or a negative `ms`, and one key labelled twice.
	 */
	public static function validate(truth: LintTruthJson): Array<String> {
		final errors: Array<String> = [
			for (field in [
				{ name: 'rule', value: truth.rule },
				{ name: 'project', value: truth.project },
				{ name: 'commit', value: truth.commit }
			]) if (field.value == '') '"${field.name}" must be non-empty'
		];
		final keys: Array<String> = [ for (e in truth.entries) dupKeyOf(e) ];
		for (i => e in truth.entries) for (error in entryErrors(e, keys[i], keys)) errors.push('entry $i (${keys[i]}): $error');
		// uniqueness on the length-prefixed key: `|` may sit inside a part, so the joined spelling can collide
		final exact: Array<String> = [ for (e in truth.entries) keyOf(e.family, e.member, e.subject) ];
		for (i => key in exact) if (exact.indexOf(key) != i) errors.push('entry $i (${keys[i]}): the key is labelled twice');
		return errors;
	}

	/**
	 * Score `findings` of `truth.rule` against `truth`: those at `minimum` (`error`, `warning`, `info`)
	 * or above, every one when it is null. Throws when none is left to score — a misspelt rule, an
	 * empty report, a severity that excludes every finding — since a score of nothing is no score.
	 */
	public static function score(truth: LintTruthJson, findings: Array<LintFindingJson>, minimum: Null<String>): LintScoreResult {
		final ofRule: Array<LintFindingJson> = findings.filter(f -> f.rule == truth.rule);
		final scored: Array<LintFindingJson> = ofRule.filter(f -> atOrAbove(f.severity, minimum));
		if (scored.length == 0)
			throw new Exception(
				ofRule.length == 0
					? 'the report holds no finding of rule "${truth.rule}"'
					: 'the report holds ${ofRule.length} finding(s) of rule "${truth.rule}", none at ${minimum ?? ''} or above'
			);
		final keys: Array<LintScoreKey> = keysOf(scored);
		final found: Map<String, LintScoreKey> = [ for (k in keys) keyOf(k.family, k.member, k.subject) => k ];
		final entryOf: Map<String, LintTruthEntryJson> = [ for (e in truth.entries) keyOf(e.family, e.member, e.subject) => e ];
		final families: Array<String> = [];
		for (k in keys) if (!families.contains(k.family)) families.push(k.family);
		for (e in truth.entries) if (!families.contains(e.family)) families.push(e.family);
		families.sort(Compare.compareString);
		final hit: (LintTruthEntryJson) -> Bool = e -> found.exists(keyOf(e.family, e.member, e.subject));
		return {
			rule: truth.rule,
			project: truth.project,
			commit: truth.commit,
			severity: minimum ?? ALL_SEVERITIES,
			excluded: ofRule.length - scored.length,
			families: [
				for (family in families)
					bucket(family, keys.filter(k -> k.family == family), truth.entries.filter(e -> e.family == family), entryOf, hit)
			],
			overall: bucket(ALL, keys, truth.entries, entryOf, hit),
			lost: [ for (e in truth.entries) if (isRecall(e) && !hit(e)) e ],
			unlabelled: [ for (k in keys) if (!entryOf.exists(keyOf(k.family, k.member, k.subject))) k ]
		};
	}

	/** A recall entry: one the score must keep finding — a `real-long` one, or one marked `recall: true`. */
	public static function isRecall(e: LintTruthEntryJson): Bool {
		return e.verdict == REAL_LONG || e.recall == true;
	}

	/** How a `dupOf` names the entry it duplicates: `family|function|subject`. */
	public static function dupKeyOf(e: LintTruthEntryJson): String {
		return '${e.family}|${e.member}|${e.subject}';
	}

	/**
	 * The score as text: a headline, a table with one row per family and an `all` row — findings, keys, the keys of each
	 * verdict, unlabelled keys, precision and recall — then every lost recall entry and up to `limit` unlabelled keys
	 * (`limit < 0`: all of them).
	 */
	public static function render(result: LintScoreResult, limit: Int): Array<String> {
		final o: LintScoreBucket = result.overall;
		final lines: Array<String> = [
			'lint-score ${result.rule} @ ${result.project} ${result.commit} (${severityLabel(result.severity)}): ${o.findings} finding(s),'
				+ ' ${o.keys} key(s), ${o.findings - o.keys} duplicate(s), ${result.excluded} below the severity'
		];
		final header: Array<String> = ['family', 'findings', 'keys'].concat(VERDICTS).concat(['unlabelled', 'precision', 'recall']);
		final rows: Array<Array<String>> = [header].concat([ for (b in result.families.concat([o])) row(b) ]);
		final widths: Array<Int> = [ for (c in 0...header.length) rows.fold((r, w) -> r[c].length > w ? r[c].length : w, 0) ];
		for (r in rows) lines.push([ for (c in 0...r.length) r[c].rpad(' ', widths[c]) ].join('  ').rtrim());
		lines.push('lost recall: ${result.lost.length}');
		for (e in result.lost) lines.push('  ${e.family}  ${e.member}  ${e.subject}  [${e.verdict}]');
		final unlabelled: Int = result.unlabelled.length;
		lines.push('unlabelled: $unlabelled');
		final shown: Int = limit < 0 || limit > unlabelled ? unlabelled : limit;
		for (k in result.unlabelled.slice(0, shown)) lines.push('  ${k.family}  ${k.member}  ${k.subject}  x${k.count}  ${k.file}');
		if (shown < unlabelled) lines.push('  … ${unlabelled - shown} more not shown — raise --limit');
		return lines;
	}

	/** The score as a JSON document: the result's fields, each bucket's verdict counts as an object in `VERDICTS` order. */
	public static function json(result: LintScoreResult): String {
		return LintScoreDocumentWriter.write({
			rule: result.rule,
			project: result.project,
			commit: result.commit,
			severity: result.severity,
			excluded: result.excluded,
			overall: bucketRecord(result.overall),
			families: [ for (b in result.families) bucketRecord(b) ],
			lost: [ for (e in result.lost) {
				family: e.family,
				member: e.member,
				subject: e.subject,
				verdict: e.verdict
			} ],
			unlabelled: [ for (k in result.unlabelled) {
				family: k.family,
				member: k.member,
				subject: k.subject,
				count: k.count,
				file: k.file
			} ]
		}, JsonFormat.instance.expandedWriteOptions);
	}

	public static function main(argv: Array<String>): Int {
		final run: LintScoreRun = report(argv);
		for (note in run.notes) Sys.stderr().writeString('dev lint-score: $note\n');
		for (line in run.lines) Sys.println(line);
		return run.status;
	}

	/**
	 * One `dev lint-score --truth <truth.json> <report.json>` run: the score and its status, 1 when a recall entry is lost.
	 * A flag it cannot read throws `UsageError`; a file missing or malformed, a truth file `validate` refuses and no finding
	 * left to score throw too, and `Dev.run` exits 2 on both — so a gate that expects movement never takes a broken truth
	 * file for a pass.
	 */
	public static function report(argv: Array<String>): LintScoreRun {
		final args: Args = new Args(argv);
		final truthPath: Null<String> = args.option('--truth');
		final level: String = args.option('--severity') ?? DEFAULT_SEVERITY;
		if (level != ALL_SEVERITIES && !LintDiff.SEVERITY_ORDER.contains(level))
			throw new UsageError('unknown --severity value "$level" (expected error|warning|info|all)');
		final format: String = args.option('--format') ?? 'text';
		if (format != 'text' && format != 'json') throw new UsageError('unknown --format value "$format" (expected text|json)');
		final limitText: String = args.option('--limit') ?? '$UNLABELLED_LIMIT';
		final limit: Null<Int> = Std.parseInt(limitText);
		if (limit == null || limit < -1) throw new UsageError('--limit expects a count, or -1 for every unlabelled key — got "$limitText"');
		final reportPath: String = args.positionals(['<report.json>'])[0];
		if (truthPath == null) throw new UsageError('needs --truth <truth.json>');
		final severity: Null<String> = level == ALL_SEVERITIES ? null : level;
		final result: LintScoreResult = score(parseTruth(readInput(truthPath)), LintDiff.parseReport(readInput(reportPath)), severity);
		return {
			lines: format == 'json' ? [json(result)] : render(result, limit),
			notes: result.excluded > 0 ? [
				'${result.excluded} finding(s) of rule "${result.rule}" below ${severity ?? ''} left unscored'
			] : [],
			status: result.lost.length == 0 ? 0 : 1
		};
	}

	/** The key of `(family, member, subject)`, each part length-prefixed so no part can run into the next. */
	private static inline function keyOf(family: String, member: String, subject: String): String {
		return '${family.length}:$family${member.length}:$member${subject.length}:$subject';
	}

	/** One table row of `render`. */
	private static function row(b: LintScoreBucket): Array<String> {
		return [b.family, '${b.findings}', '${b.keys}']
			.concat([ for (v in VERDICTS) '${b.matched[v] ?? 0}' ])
			.concat([
				'${b.unlabelled}',
				ratio(b.precision),
				b.recallEntries == 0 ? '-' : '${b.recallHit}/${b.recallEntries}'
			]);
	}

	/** A ratio rounded to two decimals, trailing zeros dropped (`0.5`, `0.67`, `1`); `-` for none (a zero denominator). */
	private static function ratio(value: Null<Float>): String {
		return value == null ? '-' : '${Math.round(value * RATIO_SCALE) / RATIO_SCALE}';
	}

	/** What a minimum severity scores, in words. */
	private static function severityLabel(severity: String): String {
		return severity == ALL_SEVERITIES ? 'every severity' : '$severity and above';
	}

	/**
	 * One bucket as a record, its verdict counts in `VERDICTS` order.
	 */
	private static function bucketRecord(b: LintScoreBucket): LintScoreBucketRecord {
		final matched: (String) -> Int = verdict -> b.matched[verdict] ?? 0;
		return {
			family: b.family,
			findings: b.findings,
			keys: b.keys,
			duplicates: b.findings - b.keys,
			matched: {
				realLong: matched(REAL_LONG),
				realShort: matched(REAL_SHORT),
				rare: matched(RARE),
				falseVerdict: matched(FALSE),
				dupOf: matched(DUP_OF),
				unknown: matched(UNKNOWN)
			},
			unlabelled: b.unlabelled,
			precision: b.precision,
			recallEntries: b.recallEntries,
			recallHit: b.recallHit,
			recall: b.recallEntries == 0 ? null : b.recallHit / b.recallEntries
		};
	}

	/** What is wrong with the entry `e`, whose key is `key`, among the entries keyed `keys` (`validate`). */
	private static function entryErrors(e: LintTruthEntryJson, key: String, keys: Array<String>): Array<String> {
		final errors: Array<String> = [];
		if (e.family == '' || e.member == '' || e.subject == '') errors.push('family, function and subject must be non-empty');
		if (!VERDICTS.contains(e.verdict)) errors.push('unknown verdict "${e.verdict}" (expected ${VERDICTS.join('|')})');
		if (e.verdict == REAL_LONG && e.recall == false)
			errors.push('a real-long entry is always recalled, so "recall": false contradicts it');
		for (error in dupOfErrors(e, key, keys)) errors.push(error);
		final kind: Null<String> = e.evidence?.kind;
		if (kind != null && !EVIDENCE_KINDS.contains(kind))
			errors.push('unknown evidence kind "$kind" (expected ${EVIDENCE_KINDS.join('|')})');
		final ms: Null<Float> = e.evidence?.ms;
		if (ms != null && ms < 0) errors.push('a negative "ms" measures nothing');
		return errors;
	}

	/** What is wrong with the `dupOf` of the entry `e` keyed `key`, among the entries keyed `keys`. */
	private static function dupOfErrors(e: LintTruthEntryJson, key: String, keys: Array<String>): Array<String> {
		final dupOf: String = e.dupOf ?? '';
		final errors: Array<String> = [];
		if (e.verdict != DUP_OF && dupOf != '') errors.push('"dupOf" belongs to verdict dup-of only');
		if (e.verdict == DUP_OF && dupOf == '') errors.push('verdict dup-of needs "dupOf", the "family|function|subject" it duplicates');
		if (e.verdict == DUP_OF && dupOf == key) errors.push('"dupOf" names the entry itself');
		final named: Int = keys.filter(k -> k == dupOf).length;
		if (e.verdict == DUP_OF && dupOf != '' && named == 0)
			errors.push('"dupOf" "$dupOf" names no entry of this truth file (expected "family|function|subject")');
		if (e.verdict == DUP_OF && named > 1) errors.push('"dupOf" "$dupOf" names $named entries — a "|" inside a part makes it ambiguous');
		return errors;
	}

	/**
	 * The distinct keys of the findings of `rule` at `severity` (every severity when null), in report order, each with how
	 * many findings carry it. A finding without `data` keys by itself: it can match no entry, and must not merge with another.
	 */
	private static function keysOf(findings: Array<LintFindingJson>): Array<LintScoreKey> {
		final keys: Array<LintScoreKey> = [];
		final keyIndex: Map<String, Int> = [];
		var undated: Int = 0;
		for (f in findings) {
			final data: Null<LintFindingDataJson> = f.data;
			final family: String = data?.family ?? NO_DATA;
			final member: String = data?.member ?? '${f.file}#${undated++}';
			final subject: String = data?.subject ?? f.message;
			final key: String = keyOf(family, member, subject);
			final at: Null<Int> = keyIndex[key];
			if (at == null) {
				keyIndex[key] = keys.length;
				keys.push({
					family: family,
					member: member,
					subject: subject,
					count: 1,
					file: f.file
				});
			} else {
				final k: LintScoreKey = keys[at];
				keys[at] = {
					family: k.family,
					member: k.member,
					subject: k.subject,
					count: k.count + 1,
					file: k.file
				};
			}
		}
		return keys;
	}

	/**
	 * Whether `severity` is `minimum` or more severe (`LintDiff.SEVERITY_ORDER`), every one under a null minimum; throws on
	 * a severity outside the order.
	 */
	private static function atOrAbove(severity: String, minimum: Null<String>): Bool {
		final rank: Int = LintDiff.SEVERITY_ORDER.indexOf(severity);
		if (rank < 0) throw new Exception('a finding of severity "$severity", which is none of ${LintDiff.SEVERITY_ORDER.join('|')}');
		return minimum == null || rank <= LintDiff.SEVERITY_ORDER.indexOf(minimum);
	}

	/** One bucket over its report `keys` and truth `entries`. */
	private static function bucket(
		family: String, keys: Array<LintScoreKey>, entries: Array<LintTruthEntryJson>, entryOf: Map<String, LintTruthEntryJson>,
		hit: (LintTruthEntryJson) -> Bool
	): LintScoreBucket {
		final matched: Map<String, Int> = [ for (v in VERDICTS) v => 0 ];
		var unlabelled: Int = 0;
		var findings: Int = 0;
		for (k in keys) {
			findings += k.count;
			final entry: Null<LintTruthEntryJson> = entryOf[keyOf(k.family, k.member, k.subject)];
			if (entry == null)
				unlabelled++;
			else
				matched[entry.verdict] = (matched[entry.verdict] ?? 0) + 1;
		}
		var known: Int = 0;
		for (v in VERDICTS) if (v != UNKNOWN) known += matched[v] ?? 0;
		final recall: Array<LintTruthEntryJson> = entries.filter(isRecall);
		return {
			family: family,
			findings: findings,
			keys: keys.length,
			matched: matched,
			unlabelled: unlabelled,
			precision: known == 0 ? null : (matched[REAL_LONG] ?? 0) / known,
			recallEntries: recall.length,
			recallHit: recall.filter(hit).length
		};
	}

	/** The text of the input file at `path`; a path that is no file throws. */
	private static function readInput(path: String): String {
		if (!FileSystem.exists(path) || FileSystem.isDirectory(path)) throw new Exception('no file at $path');
		return File.getContent(path);
	}

}
