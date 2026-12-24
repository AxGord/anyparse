package anyparse.query;

/**
 * A memo of the run's `RefsCache` that a known set of checks reads, by name: what a check declares it reads
 * (`Check.RunMemoReader`) and what `RefsCache.release` drops.
 */
enum RunMemo {

	/** The recorded visits of the seedless `NullFlow.analyze` walks (`RefsCache.nullFlowVisits`). */
	NullFlowVisits;

}
