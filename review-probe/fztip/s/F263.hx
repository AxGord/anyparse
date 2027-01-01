class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx\n$c $c xxxxx xxxxxxxxxxxxxx\nxxxxxxx/xxxxxxxxx, xxxxx/xxxxxxx xxxxxxxxxxxxxx xxx xxxxx\n$c'
			+ ' xxx/xxxxxxxxx/xxxxxxx xxxxxxx xxxxxxx/xxxxxxx, xxxxx, xxxxx\nxxx xxxxxxxxx, $name '
			+ bar('a', 'b'),
			name, a
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
