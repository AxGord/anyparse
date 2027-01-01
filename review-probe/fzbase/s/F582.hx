class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				return predField('elseIsCall', [
					bareArg(NODE, rule),
					{ name: CAP, type: macro : Int },
					{ name: SUM_MODE, type: macro : Int }
				], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '$name/xxx/xxxxxxxxxxxxxx\n'
				+ '$name xxxxxxxxx $name\n'
				+ 'xxx, xxx, xxxxxxxxxxxxxx '
				+ 'xxx xxxxx $name'
				+ ' xxxxxxxxxxxxxx ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
