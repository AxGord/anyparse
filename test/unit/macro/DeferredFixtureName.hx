package unit.macro;

@:re('\\+?[A-Z.*]*') @:rawString abstract DeferredFixtureName(String) from String to String {}
