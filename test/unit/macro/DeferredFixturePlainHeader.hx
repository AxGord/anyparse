package unit.macro;

@:re('\\[[A-Z]+\\]') @:rawString abstract DeferredFixturePlainHeader(String) from String to String {}
