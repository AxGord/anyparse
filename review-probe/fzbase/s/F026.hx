class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '${name}xxxxx xxxxxxx xxxxx/xxx\n'
		+ 'xx xxxxxxxxxxxxxx $c\n${foo(a, b)}'
		+ ' xxxxxxxxx xx xx xxxxxxx, xx/xxxxxxxxx, xxx\n'
		+ 'xxxxxxxxxxxxxx, xx $name\nxxx xx xxxxxxxxxxxxxx ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
