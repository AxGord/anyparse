package dev.compiler;

/** One line of a haxe build log that names a place, `src/a/B.hx:12: characters 3-9 : Unknown identifier : x`. */
@:peg @:schema(anyparse.grammar.markdown.MarkdownFormat) typedef CompilerMessage = {

	final file: CompilerFile;

	@:lead(':')
	final line: CompilerLine;

	@:lead(': ')
	final place: CompilerPlace;

	@:lead(' : ')
	final text: CompilerText;

}
