package dev;

/** Marker class for the macro-generated parser of `MutantRecord`; `parse` throws on malformed or wrong-shaped input. */
@:build(anyparse.macro.Build.buildParser(dev.MutantRecord))
@:nullSafety(Strict)
class MutantRecordParser {}
