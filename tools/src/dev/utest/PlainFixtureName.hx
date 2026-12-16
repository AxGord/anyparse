package dev.utest;

/** The name on a fixture row. */
@:re('[A-Za-z_][A-Za-z0-9_.]*') @:rawString abstract PlainFixtureName(String) from String to String {}
