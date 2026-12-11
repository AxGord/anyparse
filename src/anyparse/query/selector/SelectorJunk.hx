package anyparse.query.selector;

/**
 * Consumes invalid text after a closing quote up to the next path separator.
 */
@:re('[^>]+') @:rawString abstract SelectorJunk(String) from String {}
