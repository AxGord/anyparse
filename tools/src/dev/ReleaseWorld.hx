package dev;

/** What an HTTP GET answered. */
typedef HttpAnswer = { final status: Int; final body: String; }

/**
 * What `dev release` reads and moves outside its own checkout: a value, so a test hands it stand-ins. git is not here: it is
 * always the real one, on `repo`, whose `origin` a test makes a local directory.
 */
typedef ReleaseWorld = {

	final repo: String;

	/** What `gh` prints for the words; throws when it fails. */
	final gh: (words: Array<String>) -> String;

	/** What a GET of the address answers, whatever its status; throws when no answer came. */
	final get: (url: String) -> HttpAnswer;

	final env: (name: String) -> Null<String>;
	final pause: (ms: Int) -> Void;

	/** The day it is, `2026-12-31`. */
	final today: String;

}
