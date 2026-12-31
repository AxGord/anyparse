package dev;

/** A co-author trailer of a commit message with the lines it is folded over; git takes its key in any case. */
@:re('[Cc][Oo]-[Aa][Uu][Tt][Hh][Oo][Rr][Ee][Dd]-[Bb][Yy][ \\t]*:[^\\n]*(?:\\n[ \\t]+[^\\n]*)*(?:\\n|(?![\\s\\S]))') @:rawString
abstract CommitCoAuthor(String) from String to String {}
