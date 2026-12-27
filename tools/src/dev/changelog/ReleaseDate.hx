package dev.changelog;

/** The day of a release, `2026-12-31`. */
@:re('[0-9]{4}-[0-9]{2}-[0-9]{2}') @:rawString abstract ReleaseDate(String) from String to String {}
