package dev;

/** What closes a mark of a review: nothing may follow it on its line. */
@:re(' -->(?:\\n|(?![\\s\\S]))') @:rawString abstract ReviewMarkEnd(String) from String to String {}
