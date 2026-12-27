package dev.changelog;

/** One part of a release's version: a number written without a leading zero. */
@:re('(?:0|[1-9][0-9]*)') @:rawString abstract ReleaseNumber(String) from String to String {}
