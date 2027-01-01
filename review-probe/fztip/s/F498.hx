class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxx xxxxxxxxx xxxxx xxxxxxx xxxxx xxxxxxx\nxxxxxxx/xx xx\nxxxxxxx, xxxxxxxxxxxxxx, xxxxxxxxx xxxxx xxxxxxx xxxxx xxxxx '
			+ 'xxxxx xx xxxxxxx xx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx\nxxx\nxx xxxxxxx '
			+ bar('a', 'b')
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
