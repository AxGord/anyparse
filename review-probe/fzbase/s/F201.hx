class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> {
			a1();
			b1();
		}, name, 'xxxxxxx, xx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxx xx/xxxxxxxxx xxxxx $c'
		+ ' xxxxxxxxxxxxxx xxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx '
		+ bar('a', 'b')
		+ 'xxxxx xxxxx\nxxxxxxxxxxxxxx xx xxxxxxxxx\nxxxxx xxxxxxx\nxxxxxxx, xxxxxxxxx\nxxx/xxxxx xxx '); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
