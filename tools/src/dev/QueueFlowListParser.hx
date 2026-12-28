package dev;

/** Marker class for the macro-generated parser of `QueueFlowList`; `parse` throws on a text that is no flow list. */
@:build(anyparse.macro.Build.buildParser(dev.QueueFlowList))
@:nullSafety(Strict) class QueueFlowListParser {}
