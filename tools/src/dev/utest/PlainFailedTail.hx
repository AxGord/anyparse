package dev.utest;

/** A red status and any assertion marks that follow it. */
@:re(':[ \t]+(?:FAILURE|FAIL|ERROR|ERR|WARNING)(?:[ \t][^\r\n]*)?\r?$') @:rawString abstract PlainFailedTail(String) from String {}
