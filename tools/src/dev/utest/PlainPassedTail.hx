package dev.utest;

/** A passing status and any assertion marks that follow it. */
@:re(':[ \t]+OK(?:[ \t][^\r\n]*)?\r?$') @:rawString abstract PlainPassedTail(String) from String {}
