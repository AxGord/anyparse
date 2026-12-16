package dev.utest;

/** The fully qualified class name occupies its own line. */
@:re('[A-Za-z_][A-Za-z0-9_.]*\r?$') @:rawString abstract PlainClassLine(String) from String to String {}
