package dev.utest;

/** Fixture rows and group names in the legacy utest plain-text report. */
@:peg @:schema(dev.utest.PlainFixtureFormat) enum PlainFixtureLine {
	Fixture(row: PlainFixtureRow);
	ClassHeader(name: PlainClassLine);
	Detail(text: PlainDetailLine);
}
