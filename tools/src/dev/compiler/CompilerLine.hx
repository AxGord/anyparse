package dev.compiler;

/** A line number as the compiler writes one. */
@:re('[0-9]+') @:rawString abstract CompilerLine(String) from String to String {}
