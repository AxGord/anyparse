package unit;

import anyparse.check.Check;
import anyparse.check.LintConfig;
import anyparse.check.Linter;
import anyparse.grammar.haxe.query.HaxeQueryPlugin;
import anyparse.query.CachingGrammarPlugin;
import anyparse.query.CanonicalEdit;
import anyparse.query.GrammarPlugin;
import anyparse.query.IndexScope;
import anyparse.query.RunLedger;
import anyparse.query.SymbolIndex;
import anyparse.query.cli.command.LintFixDriver;
import anyparse.runtime.Span;
import sys.io.File;
import unit.cli.CliFixture;
import utest.Assert;

using Lambda;

/**
 * One `run` + `fix` pass over a fixture, both halves kept: a test reading the decline reasons the
 * fix wrote needs the very `Violation` objects the edits came from.
 */
typedef FixRun = { final violations: Array<Violation>; final edits: Array<FixEdit>; };

/**
 * What one `lint --fix` run left: every file as it stands afterwards (by the path the fixture gave it), its stderr
 * and the lines that say a fix was not written.
 */
typedef LintFixRun = { final files: Map<String, String>; final stderr: String; final refusals: Array<String>; };

/**
 * The one test kit every rule test runs a rule through, the way `lint` runs it.
 *
 * Findings are read through `Linter.collect` — the reification and suppression gates, and the per-file gates when the
 * test hands a resolver — on a `CachingGrammarPlugin` run host, never by a bare `check.run` on a bare plugin, which
 * checks a configuration production never has (no host, so no resolution index, and no gates). A fix is asked the way
 * `LintFixDriver` asks it: the same host and the REPORT index of the run's files, its edits spliced by
 * `CanonicalEdit.applyEdits`. A test that needs an index asks `index`, the run host's door. A test class keeps only a
 * one-line `violations(src)` naming its check.
 */
@:nullSafety(Strict) final class CheckFixture {

	/**
	 * The two characters that close a `final e = macro …;` quotation — where the runtime half of a
	 * gate fixture begins. The LAST occurrence is the threshold: a `};` can legitimately appear
	 * INSIDE the quotation (an object literal, a nested lambda), never in the runtime half of the
	 * fixtures this serves, so `lastIndexOf` keeps the assertion tight where `indexOf` would let a
	 * quoted finding past an early inner `};`.
	 */
	private static final QUOTATION_END: String = '};';

	/**
	 * `check`'s findings over `source` as `C.hx`, read the way production reads them: through `Linter.collect`
	 * (the reification and suppression gates) on a run host (`hosted`).
	 */
	public static function violations(check: Check, source: String, ?plugin: GrammarPlugin): Array<Violation> {
		return violationsIn(check, [{ file: 'C.hx', source: source }], plugin);
	}

	/**
	 * `violations` over a whole file set. `resolveConfig`, when given, is the per-file config the run reads, as
	 * `Linter.run` hands it: set on a `ConfigAware` check AND passed to `collect`, whose `FileGated` and
	 * `languageVersion` gates read the same answer. Enablement is not applied — the test selected the check, as
	 * `--rule` does.
	 */
	public static function violationsIn(
		check: Check, files: Array<{ file: String, source: String }>, ?plugin: GrammarPlugin, ?resolveConfig: (String) -> LintConfig
	): Array<Violation> {
		if (resolveConfig != null && check is ConfigAware) (cast check: ConfigAware).setConfigResolver(resolveConfig);
		return Linter.collect(files, hosted(plugin), [check], resolveConfig, false);
	}

	/**
	 * The findings of a run narrowed to the elements whose text holds one of `asked`, under the config `json`: only the linter
	 * hands a `WindowAnchored` check its window.
	 */
	public static function narrowed(check: Check, source: String, asked: Array<String>, json: String = '{}'): Array<Violation> {
		final config: LintConfig = LintConfig.parse(json);
		return Linter.run([{ file: 'C.hx', source: source }], new HaxeQueryPlugin(), [check], _ -> config, false, {
			window: (_, text) -> span -> asked.exists(part -> text.substring(span.from, span.to).indexOf(part) >= 0),
			keep: found -> found
		});
	}

	/**
	 * One `run` + `fix` pass the way `lint --fix` makes it: the findings `violationsIn` reads over `files`, and
	 * `check.fix` over the findings in `file` (default: the first file) with the same host and the REPORT index
	 * of `files` — the index `LintFixDriver` hands every fix.
	 */
	public static function fixRun(
		check: Check, files: Array<{ file: String, source: String }>, ?file: String, ?plugin: GrammarPlugin,
		?resolveConfig: (String) -> LintConfig
	): FixRun {
		final run: GrammarPlugin = hosted(plugin);
		final target: String = file ?? files[0].file;
		final found: Array<Violation> = violationsIn(check, files, run, resolveConfig).filter(v -> v.file == target);
		return { violations: found, edits: fixIn(check, files, found, target, run) };
	}

	/**
	 * `check.fix` over `found` — findings already read for `source` as `C.hx` — handed a run host and the
	 * report index of that one file, the way `LintFixDriver` hands them. For a test that reads the findings
	 * first and picks which of them to fix.
	 */
	public static function fixOf(check: Check, source: String, found: Array<Violation>, ?plugin: GrammarPlugin): Array<FixEdit> {
		return fixIn(check, [{ file: 'C.hx', source: source }], found, plugin);
	}

	/**
	 * `fixOf` over a whole file set: `check.fix` over `found` — findings already read for `file` (default: the
	 * first file) — handed a run host and the REPORT index of `files`, as `LintFixDriver` hands every fix. A
	 * fix is only ever asked about the findings of the file it edits, so a finding of another file is a test
	 * defect and throws rather than reaching a fix that would splice its span into the wrong source.
	 */
	public static function fixIn(
		check: Check, files: Array<{ file: String, source: String }>, found: Array<Violation>, ?file: String, ?plugin: GrammarPlugin
	): Array<FixEdit> {
		final run: GrammarPlugin = hosted(plugin);
		final target: String = file ?? files[0].file;
		final source: Null<String> = files.find(f -> f.file == target)?.source;
		if (source == null) throw 'fixIn: "$target" is not in the file set';
		final foreign: Null<Violation> = found.find(v -> v.file != target);
		if (foreign != null) throw 'fixIn: a finding of "${foreign.file}" handed to the fix of "$target"';
		return check.fix(source, found, run, IndexScope.report(files, run));
	}

	/** `fixRun`'s edits for `source` as `C.hx`. */
	public static function edits(check: Check, source: String, ?plugin: GrammarPlugin): Array<FixEdit> {
		return fixRun(check, [{ file: 'C.hx', source: source }], plugin).edits;
	}

	/**
	 * `source` after `check`'s fix, the edits spliced by `CanonicalEdit.applyEdits` — the one splice every
	 * `--fix` path uses.
	 */
	public static function fixedSource(check: Check, source: String, ?plugin: GrammarPlugin): String {
		return CanonicalEdit.applyEdits(source, edits(check, source, plugin));
	}

	/** `fixRun` over `source` as `C.hx` under the `apq.json` text `json` — the config every file of the run reads. */
	public static function fixRunUnder(check: Check, source: String, json: String): FixRun {
		final config: LintConfig = LintConfig.parse(json);
		return fixRun(check, [{ file: 'C.hx', source: source }], null, null, _ -> config);
	}

	/** `fixedSource` under the `apq.json` text `json` (`fixRunUnder`). */
	public static function fixedUnder(check: Check, source: String, json: String): String {
		return CanonicalEdit.applyEdits(source, fixRunUnder(check, source, json).edits);
	}

	/** The text of the ONE edit `fixRunUnder` makes (asserted). */
	public static function soleEditUnder(check: Check, source: String, json: String): String {
		final edits: Array<FixEdit> = fixRunUnder(check, source, json).edits;
		Assert.equals(1, edits.length, 'one edit');
		return edits[0].text;
	}

	/**
	 * The `SymbolIndex` over `files` (third-party files tagged as given), asked of the run host the way a rule asks one
	 * (`IndexScope.over`; `report` when no third-party set is named) — the one door a test takes to an index it hands a
	 * check, a fix or a query, so no test builds one by a path the tool itself never takes.
	 */
	public static function index(
		files: Array<{ file: String, source: String }>, ?plugin: GrammarPlugin, ?thirdPartyFiles: Array<String>
	): SymbolIndex {
		return IndexScope.over(files, hosted(plugin), thirdPartyFiles);
	}

	/**
	 * Assert that `violations` is exactly ONE finding and that it sits AFTER the macro quotation
	 * `source` opens with — the discriminating half of the reification-gate pair the switch-family
	 * checks carry. `source` is a fixture whose trigger shape appears TWICE, once quoted and once as
	 * real code; a check that still descends into the quotation reports both, so the count alone
	 * fails, and a check that reports the wrong one fails the position. `what` names the construct
	 * for the failure message.
	 */
	public static function assertOnlyAfterQuotation(violations: Array<Violation>, source: String, what: String): Void {
		Assert.equals(1, violations.length);
		final span: Null<Span> = violations[0].span;
		Assert.isTrue(
			span != null && span.from > source.lastIndexOf(QUOTATION_END), 'the finding must be the RUNTIME $what, not the quoted one'
		);
	}

	/**
	 * `source` as `C.hx` beside a stand-in for the Haxe std the CLI's implicit resolution scope
	 * carries — the declarations a null proof has to RESOLVE a written `String` or `haxe.io.Eof`
	 * to, since a type proves non-null only through the declaration its name reaches. Neither stub
	 * file holds a construct any null-aware check reports.
	 */
	public static function withStd(source: String): Array<{ file: String, source: String }> {
		return [
			{ file: 'C.hx', source: source },
			{
				file: 'String.hx',
				source: 'extern class String { var length(default, null):Int; function charAt(index:Int):String; '
					+ 'function toString():String; }'
			},
			{ file: 'haxe/io/Eof.hx', source: 'package haxe.io; class Eof { public function new() {} }' }
		];
	}

	/**
	 * The ids of every builtin rule, in registry order — the one spelling of "which rules are registered" a test reads.
	 */
	public static function builtinIds(): Array<String> {
		return Linter.builtins().map(check -> check.id());
	}

	/**
	 * Whether the builtin registry holds a rule with this id.
	 */
	public static function isRegistered(id: String): Bool {
		return Linter.byId(id) != null;
	}

	/**
	 * Fails unless the builtin registry holds a rule with this id.
	 */
	public static function assertRegistered(id: String, ?pos: haxe.PosInfos): Void {
		Assert.notNull(Linter.byId(id), 'rule `$id` is not in Linter.builtins()', pos);
	}

	/**
	 * One real `lint --fix` run of `check` over `files`, written to a scratch directory and run through `LintFixDriver.runLintFix`
	 * — the path a `CrossFileFix` rule's edits take in production (grouped, staged all-or-nothing, canonicalized, committed), which
	 * a test that splices `crossFileFix` edits itself with `CanonicalEdit.applyEdits` never meets: a fixture the writer does not
	 * hold canonical is refused here and spliced happily there. `outside` are files the run resolves against but does not lint (a
	 * host module beyond the lint scope); `json` is the `apq.json` text every file reads.
	 */
	public static function lintFixed(
		check: Check, files: Array<{ file: String, source: String }>, json: String = '{}', ?outside: Array<{ file: String, source: String }>
	): LintFixRun {
		#if (sys || nodejs)
		final beside: Array<{ file: String, source: String }> = outside ?? [];
		final root: String = CliFixture.writeTree('checkfix', files.concat(beside).map(f -> { name: f.file, source: f.source }));
		final config: LintConfig = LintConfig.parse(json);
		final after: Map<String, String> = [];
		var said: String = '';
		CliFixture.always(CliFixture.removeDir.bind(root), () -> {
			final held: Array<{ file: String, source: String }> = files.map(f -> { file: '$root/${f.file}', source: f.source });
			final resolution: Null<ResolutionScope> = outside == null
				? null
				: {
					declared: true,
					sources: () -> {
						report: held.concat(beside.map(f -> { file: '$root/${f.file}', source: f.source })),
						projectRoots: [],
						library: new LibrarySources([])
					}
				};
			said = CliFixture.captureStderr(() ->
				LintFixDriver.runLintFix(
					held, [check], new HaxeQueryPlugin(), _ -> config, false, resolution, [], true, null, false, new RunLedger()
				)
			);
			for (f in files.concat(beside)) after[f.file] = File.getContent('$root/${f.file}');
		});
		return {
			files: after,
			stderr: said,
			refusals: said.split('\n').filter(line -> line.indexOf('cross-file fix') != -1 && line.indexOf('not written') != -1)
		};
		#else
		return { files: [ for (f in files) f.file => f.source ], stderr: '', refusals: [] };
		#end
	}

	/**
	 * `plugin` as the run host every production lint goes through — a `CachingGrammarPlugin`, the `SymbolIndexHost`:
	 * itself when it already is one, else wrapped the way `Linter.run` wraps it; a fresh host over the Haxe plugin, with no
	 * resolution scope, when none is given.
	 */
	private static function hosted(?plugin: GrammarPlugin): GrammarPlugin {
		return if (plugin == null)
			new CachingGrammarPlugin(new HaxeQueryPlugin())
		else if (plugin is CachingGrammarPlugin)
			plugin
		else
			new CachingGrammarPlugin(plugin);
	}

}
