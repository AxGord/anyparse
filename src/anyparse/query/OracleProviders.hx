package anyparse.query;

import anyparse.check.Check.NameSite;
import anyparse.check.Check.TypeOracle;
import anyparse.check.FactsOracle;
import anyparse.check.LintConfig;
import anyparse.check.config.OracleDeclarationReader;
import anyparse.query.OracleProvider.CompiledSet;
import anyparse.query.OracleProvider.DisplayTypeOracle;
import anyparse.query.OracleProvider.NameProof;
import anyparse.query.OracleProvider.OracleBaseline;
import anyparse.query.OracleProvider.OracleCoverageMemo;
import anyparse.query.OracleProvider.OracleDecision;
import anyparse.query.OracleProvider.OracleExclusion;
import anyparse.query.OracleProvider.OracleOutcome;
import anyparse.query.OracleProvider.OracleReading;
import anyparse.query.OracleProvider.PreparedOracles;
import anyparse.query.OracleProvider.StartedProbe;
import anyparse.query.OracleProvider.UsableCoverage;
import anyparse.query.ReachLiveness.ReachBuilds;
import anyparse.query.TypeSyntax.TypeSyntaxReader;
import anyparse.runtime.Span;

/** The handle a grammar with no compiler answers a started probe with: nothing runs, so nothing is found or left. */
@:nullSafety(Strict) private final class NoCompiles<T> implements StartedProbe<T> {

	public function new() {}

	public function finish(): Null<T> {
		return null;
	}

	public function abandon(): Void {}

}

/** A grammar's missing compiler oracle: compiles nothing, so every verdict is `Unavailable` and nothing is judged. */
@:nullSafety(Strict) private final class AbsentOracle implements OracleProvider implements NameProof {

	public function new() {}

	public function invocations(): Int {
		return 0;
	}

	public function judging(oracles: Array<OracleConfig>): OracleBaseline {
		return { judging: [], excluded: [], verdict: Unavailable(OracleProviders.NO_ORACLE) };
	}

	public function typecheck(hxml: String, cwd: Null<String>, defines: Array<String>): OracleOutcome {
		return Unavailable(OracleProviders.NO_ORACLE);
	}

	public function typecheckAll(oracles: Array<OracleConfig>, verbose: Bool): OracleOutcome {
		return Unavailable(OracleProviders.NO_ORACLE);
	}

	public function typecheckDeciding(oracles: Array<OracleConfig>, verbose: Bool): OracleDecision {
		return { outcome: Unavailable(OracleProviders.NO_ORACLE), decidedBy: null, confirmed: [] };
	}

	public function isSource(file: String): Bool {
		return false;
	}

	public function moduleUnder(classPaths: Array<String>, file: String): Null<String> {
		return null;
	}

	public function typecheckEachReading(
		oracles: Array<OracleConfig>, stopAfterFailure: Bool, ?parallel: Int, ?decisive: String -> Bool
	): Array<OracleReading> {
		return [ for (_ in oracles) { outcome: Unavailable(OracleProviders.NO_ORACLE), parsed: null } ];
	}

	public function serverTypecheck(hxml: String, cwd: Null<String>, paths: Array<String>, defines: Array<String>): Null<OracleOutcome> {
		return null;
	}

	public function exclusionKey(exclusion: OracleExclusion): String {
		return '${exclusion.config.hxml}\n${exclusion.cause}';
	}

	public function usableOnce(memo: OracleCoverageMemo, oracles: Array<OracleConfig>, excluded: Array<OracleExclusion>): UsableCoverage {
		return {
			configs: [],
			coverages: [],
			unknown: [],
			excluded: [],
			stop: OracleProviders.NO_ORACLE
		};
	}

	public function probedOnce(memo: OracleCoverageMemo, oracles: Array<OracleConfig>): Array<CompiledSet> {
		return [];
	}

	public function nameProof(): NameProof {
		return this;
	}

	public function startDisplay(
		typeSyntax: TypeSyntaxReader, hxml: String, cwd: Null<String>, defines: Array<String>
	): Null<DisplayTypeOracle> {
		return null;
	}

	public function answerFor(judges: () -> UsableCoverage, plugin: GrammarPlugin): Void {}

	public function sameDeclarations(
		file: String, before: String, after: String, sites: Array<NameSite>, edits: Array<{ span: Span, text: String }>
	): Array<Bool> {
		return [ for (_ in sites) false ];
	}

	public function oracleKey(oracle: OracleConfig): String {
		return [oracle.hxml, oracle.dir ?? ''].concat(oracle.defines).join('\n');
	}

	public function readDeclaration(declared: OracleDeclared, drops: Array<String>): Array<OracleConfig> {
		return OracleDeclarationReader.read(declared.raw, declared.baseDir, drops, null);
	}

	public function describeOracle(oracle: OracleConfig): String {
		return oracle.defines.length == 0 ? oracle.hxml : '${oracle.hxml} -D ${oracle.defines.join(' -D ')}';
	}

	public function fingerprint(hxml: String, cwd: Null<String>, defines: Array<String>, memo: Map<String, String>): Null<String> {
		return null;
	}

	public function lookupVerdict(hxml: String, cwd: Null<String>, fingerprint: String, defines: Array<String>): Null<OracleOutcome> {
		return null;
	}

	public function storeVerdictIfUnchanged(
		hxml: String, cwd: Null<String>, fingerprint: String, outcome: OracleOutcome, defines: Array<String>, memo: Map<String, String>,
		parsed: Null<Array<String>>
	): Bool {
		return false;
	}

	public function recordedReject(oracles: Array<OracleConfig>, file: String, before: String, after: String, whole: Bool): Bool {
		return false;
	}

	public function recordReject(
		oracles: Array<OracleConfig>, file: String, before: String, after: String, errors: String, whole: Bool
	): Void {}

	public function forgetRejects(oracles: Array<OracleConfig>): Void {}

	public function classPaths(hxml: String, cwd: Null<String>): Array<String> {
		return [];
	}

	public function classRoots(hxml: String, cwd: Null<String>): Null<Array<String>> {
		return null;
	}

	public function classPathsLack(oracles: Array<OracleConfig>, compiles: Bool): (module: String) -> Bool {
		return _ -> false;
	}

	public function prepareBuilds(oracles: Array<OracleConfig>): PreparedOracles {
		return { oracles: oracles, notes: [] };
	}

	public function releaseBuilds(oracles: Array<OracleConfig>): Void {}

	public function attachRun(
		oracles: Array<OracleConfig>, persisted: Bool, written: () -> Array<String>, grammar: GrammarPlugin
	): Array<OracleConfig> {
		return oracles;
	}

	public function startServers(oracles: Array<OracleConfig>): Void {}

	public function stopServers(oracles: Array<OracleConfig>): Void {}

	public function startFacts(oracles: Array<OracleConfig>): StartedProbe<CompilerFacts> {
		return new NoCompiles();
	}

	public function startBuilds(oracles: Array<OracleConfig>): StartedProbe<ReachBuilds> {
		return new NoCompiles();
	}

	public function probeBuilds(oracles: Array<OracleConfig>): Null<ReachBuilds> {
		return null;
	}

	public function storedBuilds(oracles: Array<OracleConfig>): Null<ReachBuilds> {
		return null;
	}

	public function factsForFix(grammar: GrammarPlugin, file: String, source: String): Null<FactsOracle> {
		return null;
	}

	public function factsForFixRun(grammar: GrammarPlugin, file: String, source: String): Null<FactsOracle> {
		return null;
	}

	public function factsForFiles(
		grammar: GrammarPlugin, files: Array<{ file: String, source: String }>, fallback: () -> Null<TypeOracle>
	): Null<FactsOracle> {
		return null;
	}

}

/**
 * The one answer to "which compiler oracle does a run's grammar supply": the plugin's own `OracleProvider`, looked up
 * through a `CachingGrammarPlugin` to the grammar it wraps, or an oracle that is never available for a grammar that
 * supplies none — so a verified phase on such a grammar declines every risky edit instead of compiling with a stranger.
 */
@:nullSafety(Strict) final class OracleProviders {

	/** The `Unavailable` reason every answer of a grammar without a compiler oracle carries. */
	public static final NO_ORACLE: String = 'this grammar supplies no compiler oracle';

	/** `plugin`'s compiler oracle — never null; see the type's doc for a grammar that has none. */
	public static function of(plugin: GrammarPlugin): OracleProvider {
		return firstOf([plugin]);
	}

	/** The compiler oracle of the first of `plugins` that supplies one: a run touching several grammars asks the one with a compiler. */
	public static function firstOf(plugins: Array<GrammarPlugin>): OracleProvider {
		for (plugin in plugins) {
			final grammar: GrammarPlugin = plugin is CachingGrammarPlugin ? (cast plugin: CachingGrammarPlugin)._inner : plugin;
			if (grammar is OracleProvider) return cast grammar;
		}
		return new AbsentOracle();
	}

	/**
	 * Read `config`'s `compilerOracle` declarations so their dropped entries are reported, for a command that discovers a
	 * config and never asks it for builds: the warning is the only sign that an entry the project wrote is gone.
	 */
	public static function reportDrops(config: LintConfig, plugin: GrammarPlugin, notes: Array<ConfigNote>): Void {
		config.compilerOracles(of(plugin), notes); // noqa: unused-return-value
	}

}
