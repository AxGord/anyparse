class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxx xxxxx ${foo(a, b)}\nxxx xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxx xxxxxxxxxxxxxx $name'
			+ ' xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxx $c xxxxxxxxx\nxxxxx\nxx xxx xx, $name, $name'
			+ '/xxxxxxxxx, xxx xx xx xxxxxxx/xxx xxxxxxxxx xxx xxx xx xxxxx xxxxxxxxx xxxxxxx $name $name'
			+ ' xxxxxxxxx xxx xxxxxxx xxxxxxxxx xxxxx xxxxx xxxxx/xxxxxxxxx xxxxxxxxx xxxxx\nxx, $name\nxx $name '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
