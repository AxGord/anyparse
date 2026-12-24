package anyparse.check.haxe.oracle;

import anyparse.check.LintConfig.OracleConfig;
import anyparse.check.haxe.oracle.ReachBuildsCache.ReachBuildsKey;
import anyparse.check.haxe.oracle.ReachDefinesProbe.DefinesProbe;
import anyparse.query.OracleProvider.StartedProbe;
import anyparse.query.ReachLiveness.ReachBuilds;

/**
 * The one answer to "how does a run's probe of the builds pair with their stored record": the key is taken before the
 * compiles begin and the builds are stored under it when they are read, so a tree that moved meanwhile stores nothing. A run
 * that may read what an earlier one stored (`OracleRunMemo.readsStored`) and finds the record of this very input compiles nothing.
 */
@:nullSafety(Strict) final class ReachBuildsRun implements StartedProbe<ReachBuilds> {

	/** The define probe compiling, or null when the stored builds answer. */
	public final probe: Null<DefinesProbe>;

	private final _oracles: Array<OracleConfig>;
	private final _held: Null<ReachBuilds>;
	private final _key: Null<ReachBuildsKey>;

	public function new(oracles: Array<OracleConfig>) {
		_oracles = oracles;
		_held = stored(oracles);
		_key = _held == null ? ReachBuildsCache.fingerprint(oracles) : null;
		probe = _held == null ? ReachDefinesProbe.start(oracles) : null;
	}

	public function finish(): Null<ReachBuilds> {
		if (probe == null) return _held;
		final found: Null<ReachBuilds> = ReachDefinesProbe.finish(probe);
		ReachBuildsCache.store(_oracles, _key, found);
		return found;
	}

	public function abandon(): Void {
		if (probe != null) ReachDefinesProbe.abandon(probe);
	}

	/** The builds of `oracles`: the ones stored for the input they read now, else probed now and stored under it. */
	public static function probeNow(oracles: Array<OracleConfig>): Null<ReachBuilds> {
		final held: Null<ReachBuilds> = stored(oracles);
		if (held != null) return held;
		final key: Null<ReachBuildsKey> = ReachBuildsCache.fingerprint(oracles);
		final found: Null<ReachBuilds> = ReachDefinesProbe.probeAll(oracles);
		ReachBuildsCache.store(oracles, key, found);
		return found;
	}

	/** The builds an earlier run stored for the input `oracles` read now, when their run may read them; null otherwise. */
	private static function stored(oracles: Array<OracleConfig>): Null<ReachBuilds> {
		return OracleRunMemo.of(oracles)?.readsStored() == true ? ReachBuildsCache.load(oracles) : null;
	}

}
