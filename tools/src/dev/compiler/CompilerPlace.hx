package dev.compiler;

/** The part of a file a compiler message stands on, after its first line: columns of that line or a run of lines. */
@:re('(?:characters?|lines?) [0-9]+(?:-[0-9]+)?') @:rawString abstract CompilerPlace(String) from String to String {}
