package dev;

/** Generated reader of a commit message; it takes every text. */
@:build(anyparse.macro.Build.buildParser(dev.CommitMessage))
@:nullSafety(Strict) class CommitMessageParser {}
