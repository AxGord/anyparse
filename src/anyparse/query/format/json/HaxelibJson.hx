package anyparse.query.format.json;

/**
 * Declarative schema for the `haxelib.json` keys the engine reads:
 * `classPath`, the library's source subdirectory relative to its
 * `haxelib libpath` root (`"src"` for openfl, absent/empty for a
 * root-sourced lib; `HaxelibResolver.sourceDirFrom`), and `version`
 * (`Cli.version`). Parsed by the macro-generated `HaxelibJsonParser`
 * (ByName struct lowering).
 *
 * A real `haxelib.json` carries many more keys (`name`, `url`, `license`,
 * `tags`, `description`, `dependencies`, `contributors`, …) — all dropped
 * by the `UnknownPolicy.Skip` inherited from `JsonFormat`.
 */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef HaxelibJson = {

	@:optional
	var classPath: String;

	@:optional
	var version: String;

};
