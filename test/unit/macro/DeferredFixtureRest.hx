package unit.macro;

@:re('[\\s\\S]+') @:rawString abstract DeferredFixtureRest(String) from String to String {}
