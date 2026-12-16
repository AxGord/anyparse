package dev.utest;

/** Recognizes a legacy fixture row without imposing syntax on its free-form detail lines. */
@:build(anyparse.macro.Build.buildParser(dev.utest.PlainFixtureLine))
@:nullSafety(Strict) final class PlainFixtureLineParser {}
