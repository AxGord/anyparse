class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx xxxxx $c, xxxxxxx/xxxxx xx xx\nxxx\nxxxxx/xxxxxxx\nxxxxxxxxx\nxxx xxxxxxx xxxxxxx/xxxxxxx xx, $c\n'
			+ 'xxxxxxxxxxxxxx/xxxxxxx xxxxxxx xxxxxxx xxxxxxx\nxx\nxxxxx\nxxxxxxxxx ',
			name, a
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
