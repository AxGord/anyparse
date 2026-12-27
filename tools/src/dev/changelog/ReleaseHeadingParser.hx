package dev.changelog;

/** Generated reader of a `ReleaseHeading`; `parse` throws on any other heading. */
@:build(anyparse.macro.Build.buildParser(dev.changelog.ReleaseHeading))
@:nullSafety(Strict) final class ReleaseHeadingParser {}
