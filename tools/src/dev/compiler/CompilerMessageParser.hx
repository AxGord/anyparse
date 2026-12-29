package dev.compiler;

/** Generated reader of a `CompilerMessage`; `parse` throws on a line of any other form. */
@:build(anyparse.macro.Build.buildParser(dev.compiler.CompilerMessage))
@:nullSafety(Strict) final class CompilerMessageParser {}
