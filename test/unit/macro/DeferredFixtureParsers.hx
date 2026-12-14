package unit.macro;

@:build(anyparse.macro.Build.buildParser(unit.macro.DeferredFixtureRoot, { spans: true }))
@:nullSafety(Strict) final class DeferredFixtureSpanParser {}

@:build(anyparse.macro.Build.buildParser(unit.macro.DeferredFixtureStrictLine, { spans: true }))
@:nullSafety(Strict) final class DeferredFixtureStrictSpanParser {}

@:build(anyparse.macro.Build.buildParser(unit.macro.DeferredFixtureRoot))
@:nullSafety(Strict) final class DeferredFixtureParsers {}
