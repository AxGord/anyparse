class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxxxxxxx xxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxx xx, xxxxxxxxx\nxxxxx xxxxx, $name xx\n'
			+ 'xxxxxxx xxxxx xxxxx xx/$name xxxxxxx xxxxxxxxxxxxxx xxxxxxx, xxxxxxx, xx '
			+ bar('a', 'b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
