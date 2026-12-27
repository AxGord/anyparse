package dev.changelog;

/** The version of a release, `1.2.3`, no part with a leading zero: the release workflow refuses any other form. */
@:re('(?:0|[1-9][0-9]*)\\.(?:0|[1-9][0-9]*)\\.(?:0|[1-9][0-9]*)') @:rawString abstract ReleaseVersion(String) from String to String {}
