package dev.compiler;

/** The path of the source file a compiler message stands in. */
@:re('[^:\\n]+\\.hx') @:rawString abstract CompilerFile(String) from String to String {}
