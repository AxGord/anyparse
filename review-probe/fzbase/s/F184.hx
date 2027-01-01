class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxxxxxxxxx\nxxxxxxx xxxxxxx/xxx xxxxxxxxx\nxxxxx xxx xxxxx/xxxxxxx, xx xxxxxxxxxxxxxx, xxxxx xxxxx xx xxxxxxxxx xxxxx '
			+ 'xx/xxx xxxxxxxxx xx xxxxxxxxx xxxxx xxx xxxxxxx\nxxxxxxxxxxxxxx, '
			+ bar('a', 'b')
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
