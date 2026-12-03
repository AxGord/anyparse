package dev;

/**
 * One accepted mutant survivor, as `test/testkit/mutants/<package>.json` spells it: the member the mutant cut, the operator that
 * made it (`operator` in the document, a Haxe keyword as a field), the node it changed (`site`, `<Kind>:<index>` inside the
 * member), a hash of that node's structure and why the survivor is harmless. An edit of the node changes the hash and so
 * retires the record.
 */
@:peg
@:schema(anyparse.grammar.json.JsonFormat)
@:ws
typedef MutantRecord = {

	var type: String;
	var member: String;

	@:key('operator')
	var mutator: String;

	var site: String;
	var hash: String;
	var reason: String;

};
