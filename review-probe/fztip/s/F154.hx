class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx/xxxxx xxxxxxxxxxxxxx xx xxxxx xxxxxxxxx xxxxxxx, xx xxxxx\nxxxxx xxx xx xx/xxxxxxx, xxxxxxxxx\n'
			+ 'xxxxxxx/xxxxxxx, xxxxx xxxxxxx $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
