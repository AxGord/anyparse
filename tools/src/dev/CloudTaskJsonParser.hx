package dev;

/** Marker class for the macro-generated parser of `CloudTaskJson`; `parse` throws on malformed or wrong-shaped input. */
@:build(anyparse.macro.Build.buildParser(dev.CloudTaskJson))
@:nullSafety(Strict) class CloudTaskJsonParser {}
