package unit.macro;

import anyparse.runtime.DeferredBodies.DeferredBatch;

@:drainDeferred('\\r?\\n', '([^\\r\\n]*)\\r?\\n')
abstract DeferredFixtureStrictDrain(DeferredBatch) from DeferredBatch to DeferredBatch {}
