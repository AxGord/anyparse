package anyparse.grammar.haxe.format;

/**
 * Closed set of values the haxe-formatter `lineEnds.lineEndCharacter`
 * field accepts. `HaxeFormatConfigLoader` maps them to the runtime
 * `WriteOptions.lineEnd` String:
 *
 * - `"LF"` → `"\n"` (Unix)
 * - `"CRLF"` → `"\r\n"` (Windows)
 * - `"CR"` → `"\r"` (legacy Mac)
 * - `"auto"` (the default) names none: a file keeps its own ending
 *   (`anyparse.runtime.LineEnding`), and text written from no source
 *   ends its lines in `"\n"`
 */
enum abstract HxFormatLineEndCharacter(String) to String {
	final Auto = 'auto';
	final LF = 'LF';
	final CR = 'CR';
	final CRLF = 'CRLF';
}
