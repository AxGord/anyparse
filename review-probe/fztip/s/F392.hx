class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxx\nxxxxx\nxx\nxxxxx xxxxxxxxx xx\nxxxxx/xxxxxxx xxxxx, xxxxxxx\nxx xxxxx\n'
			+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxx xxxxxxx\nxxx xxxxxxx\nxxxxxxxxxxxxxx/xxx\nxxxxxxxxxxxxxx xxxxx xxxxxxx\n'
			+ 'xx, xxxxxxx, xxxxx/xxxxxxxxxxxxxx\nxx/xx/xx xx xx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx\nxxxxx\n'
			+ 'xxxxx, xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxx, xxx, xxxxxxx xxxxxxxxxxxxxx\nxxxxx/xxxxxxxxx xxxxxxx xx $name'
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
