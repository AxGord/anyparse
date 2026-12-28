package dev;

/** A plain item of a flow list, kept as written: it holds no bracket, brace or comma and opens with no quote. */
@:re('[^\\s"\'\\[\\]{},](?:[^\\[\\]{},]*[^\\s\\[\\]{},])?') @:rawString abstract QueuePlainLit(String) from String to String {}
