class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		return predField('elseIsCall', [
			bareArg(NODE, rule),
			{ name: CAP, type: macro : Int },
			{ name: SUM_MODE, type: macro : Int }
		], macro : Bool, macro anyparse.grammar.haxe.glue.HxTernaryBranchBlocks.isPlainHead(c, a, b), '$name xxxxxxxxxxxxxx $c/${foo(a, b)}'
		+ ', xx $name xxx/$name $c xx\n$name\n'
		+ 'xxxxxxxxx $name\n$name xxxxxxxxx\n'
		+ 'xxxxx xxx, xx xx\n$c xxxxxxxxxxxxxx '
		+ 'xxx xxxxxxxxxxxxxx\nxxx xxx/xx $name'
		+ ', $name/$name $name xxxxxxxxxxxxxx\n'
		+ '$name xxxxx/xx, ${foo(a, b)}, $name'
		+ '/xxx ${foo(a, b)}/xxxxx, ${foo(a, b)}'
		+ ', $c ${foo(a, b)} xxxxxxxxx/$name\n'
		+ '$name xxxxxxxxx xx/xx xxxxx/xxxxxxx '
		+ 'xxxxx, xxx xxx $name ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
