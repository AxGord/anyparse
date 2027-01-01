class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxx, xx\nxxxxxxx xxxxxxxxx, $name/xxxxxxxxx xx\nxxx xxxxx\n'
			+ 'xxxxxxxxxxxxxx, xxxxxxx/xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxx, xx xxxxx xxxxxxxxx\nxxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx/xxxxx $name'
			+ ' xxxxxxx xxxxxxxxx xxxxx, xxx xxxxx $c xxxxx xxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxx\n'
			+ 'xxxxxxxxxxxxxx xxxxxxx xxxxx xxxxxxx xxxxxxx, xxxxxxxxxxxxxx xx xxx\nxx\nxxxxxxx xxxxxxx xxxxxxx xxxxxxxxxxxxxx '
			+ bar('a', 'b'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
