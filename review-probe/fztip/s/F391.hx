class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxx xxx/xxxxxxxxx/xxxxxxxxxxxxxx xx xx xxx\nxxxxxxxxx, xxxxxxxxx xx xxxxxxxxx/xxxxx xxxxxxxxx xxxxxxxxxxxxxx\n'
			+ 'xx xxx xxxxxxx xxxxx xxxxx xxxxxxxxxxxxxx xxx xxxxx, xxx\nxxxxxxx\nxxx/xxxxxxx/xx\n'
			+ 'xx xx, xxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxx xxxxxxxxx xxxxxxx '
			+ bar('a', 'b')
			+ 'xxx, xxxxxxx\nxxxxxxx, xxx xxxxxxxxx/xxxxxxx xxxxxxxxx/xxxxx/xxxxxxxxxxxxxx/$c\nxxxxxxxxxxxxxx '
		); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
