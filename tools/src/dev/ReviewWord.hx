package dev;

/** What a mark of a review names, a verdict or a commit; empty when the review step had none to name. */
@:re('[0-9A-Za-z]*') @:rawString abstract ReviewWord(String) from String to String {}
