package unit.macro;

import anyparse.runtime.DeferredBodies.DeferredBatch;

@:memo
@:drainDeferred('\\r?\\n', '([^\\r\\n]*)(?:\\r?\\n|$)')
abstract DeferredFixtureDrain(DeferredBatch) from DeferredBatch to DeferredBatch {}
