package dev.utest;

/** Uninterpreted text in the plain reporter's detail section. */
@:re('[^\n]*') @:rawString abstract PlainDetailLine(String) from String {}
