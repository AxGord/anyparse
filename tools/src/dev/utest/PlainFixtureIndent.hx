package dev.utest;

/** Horizontal indentation before a fixture name. */
@:re('[ \t]+') @:rawString abstract PlainFixtureIndent(String) from String to String {}
