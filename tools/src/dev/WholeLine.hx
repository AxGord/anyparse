package dev;

/** A line of a text with its break; the last one may lack the break, and then it is not empty. */
@:re('[^\\n]*\\n|[^\\n]+') @:rawString abstract WholeLine(String) from String to String {}
