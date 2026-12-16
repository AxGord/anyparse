package dev.utest;

/** The status of a fixture determines whether it carries failure evidence. */
enum PlainFixtureTail {
	Passed(tail: PlainPassedTail);
	Failed(tail: PlainFailedTail);
}
