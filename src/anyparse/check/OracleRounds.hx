package anyparse.check;

import anyparse.core.PhaseTimings;
import anyparse.query.OracleProvider.OracleOutcome;

/**
 * Why a `lint --fix` run asked the compiler oracle to judge a candidate tree: the tag every
 * `OracleRound` carries, printed in the run's summary and in its `APQ_TIMINGS` rows.
 */
enum abstract OracleRoundSource(String) to String {

	/** The safe pass's net: the typecheck after its writes, each narrowing round and each isolation probe. */
	var SafePass = 'safe-pass';

	/** A risky check's whole candidate set, judged together. */
	var Batch = 'batch';

	/** The candidates a rejected set's errors did not blame, judged together again. */
	var Cleared = 'cleared';

	/** One half of a rejected set whose errors blamed no candidate. */
	var Halving = 'halving';

	/** Rejected candidates that name one another, judged together. */
	var Coupled = 'coupled';

	/** One candidate judged on its own: blamed by a rejected set's errors, recorded as rejected earlier, or left by an unavailable set. */
	var Alone = 'alone';

	/** The units of a candidate the writer accepts, judged after it refused the whole edit set. */
	var WriterNarrowed = 'writer-narrowed';

	/** A bisect probe: a subset of a rejected candidate's edit units. */
	var BisectProbe = 'bisect';

	/** The confirm of the edit units a bisect kept. */
	var Complement = 'complement';

	/** The oracle-assisted phase's batch, and each of its passes after a revert. */
	var Assisted = 'assisted';

}

/** One typecheck a `lint --fix` run spent on a candidate tree. */
typedef OracleRound = {

	/** How many candidate files the round judged at once. */
	final files: Int;

	final source: OracleRoundSource;

}

/**
 * The one answer to "which oracle rounds did one `lint --fix` run spend, and on what": every round in order,
 * tagged with its source, each also timed as an `oracle round <source>` row of `APQ_TIMINGS`.
 * One per run, never process-scoped (docs/design-principles.md § 2).
 */
@:nullSafety(Strict) final class OracleRounds {

	/** Every round recorded so far, in the order the run spent them. */
	public final spent: Array<OracleRound> = [];

	public function new() {}

	/** Record one round of `files` candidate files from `source`, and run its typecheck `ask`. */
	public function judge(source: OracleRoundSource, files: Int, ask: () -> OracleOutcome): OracleOutcome {
		spent.push({ files: files, source: source });
		return PhaseTimings.measure('oracle round $source', ask);
	}

}
