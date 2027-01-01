class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxx xxxxxxx, $name xxx xxxxxxxxxxxxxx xxxxx/xxxxxxx\nxx\nxxxxxxx xx xxxxxxx, xxxxxxxxx\nxxx\n'
			+ 'xxxxxxx xx, xxx xxxxx, xxx ${foo(a, b)} xx, ${foo(a, b)} xxxxxxxxx/xx, $name/xxxxx xxxxxxxxx, xxxxxxxxx xx, xxxxxxxxxxxxxx\n'
			+ 'xxxxxxxxx $c xx, xx xxxxxxx\nxxxxxxxxx/xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx/xx\nxx/xxx ${foo(a, b)} $name\nxx xxx xxxxxxxxx $name'
			+ ', xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx, ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
