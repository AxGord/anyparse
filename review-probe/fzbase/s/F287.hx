class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xx xxxxx xxxxx $c ${foo(a, b)}\nxxx, xxxxxxx\n$c $name xxxxx xxxxxxxxx, xx, xxxxxxx xxxxxxxxx xxxxxxx\nxx\n$name'
			+ ' xxxxxxxxxxxxxx, ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
