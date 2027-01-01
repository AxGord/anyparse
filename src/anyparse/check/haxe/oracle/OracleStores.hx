package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.facts.TypedFactsCache;

/**
 * The one answer to "what may the stores of the compiler oracle still say of a checkout whose build was rejected": nothing by the
 * order of its answers, only what they hold of the very content.
 *
 * Each store learns of a state from the compiles it keeps, a green one or one of its own kind of run, so past a rejection it can
 * still name the green before it as the last. Back at those sources that green would answer, though a file no fingerprint of the
 * sources sees, a table a macro reads, may be the one that was rejected.
 */
@:nullSafety(Strict) final class OracleStores {

	/** Drop the baseline of `oracle`, and which verdict and which facts its checkout had last. */
	public static function forget(oracle: OracleConfig): Void {
		OracleBaselineCache.forget(oracle);
		OracleCache.forget(oracle);
		TypedFactsCache.forget(oracle);
	}

}
