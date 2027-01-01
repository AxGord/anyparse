class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xx xx/xx/xxxxx, xxxxxxx\nxxx, xxxxxxx\n'
			+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx/xxx xx xxx/xxxxxxxxx xx xxx xxx, xxxxxxxxx xxxxx xxxxx, xx\nxxx, xxxxxxxxx xx/xxxxx '
			+ 'xxxxxxx xxxxxxx xxxxx xxxxx xxx\nxx xxxxxxxxxxxxxx xxxxx/xx xx xxx xxxxxxx\nxx xxx xxxxxxxxxxxxxx\nxx xxxxxxxxxxxxxx xx\n'
			+ 'xxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx\nxx/xxx\nxxxxxxxxx xxxxxxx xxxxxxx xxxxxxxxx/xxxxxxxxxxxxxx xxx xxxxxxxxx xxxxxxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
