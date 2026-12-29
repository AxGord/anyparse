package dev.compiler;

/** What a compiler message says, to the end of its line. */
@:re('[^\\n]*') @:rawString abstract CompilerText(String) from String to String {}
