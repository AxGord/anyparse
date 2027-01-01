class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxxxxxxx\nxxxxxxx xxxxxxx xxxxxxxxx, xxxxx, xxx, xxx xxxxxxxxxxxxxx '
			+ bar('a', 'b')
			+ 'xxxxx ${name}, xxx xxxxxxxxx xxxxxxxxxxxxxx\n${foo(a, b)} xxxxxxxxx xxxxxxxxx, xxx\n${name}, ';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
