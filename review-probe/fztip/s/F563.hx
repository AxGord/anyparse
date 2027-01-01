class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx xx $name, xxxxxxxxxxxxxx\n$name/xxxxxxxxx xxxxx xx\nxxxxx xxx, xxxxxxxxx, xxxxxxxxx/xxxxxxxxx/xxx xxx, xxxxxxxxxxxxxx\n'
			+ '$name\nxxxxxxx xxxxxxxxxxxxxx xxxxx\nxxxxxxxxx/xxxxx\n'
			+ 'xxxxxxx, xx xx xxxxxxxxxxxxxx/xxxxxxxxx/xxxxxxx xx/xx xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxx $c xxxxxxxxx xxxxxxxxxxxxxx $name'
			+ ' xxxxx\nxxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxx xxx\nxxxxx, xx xxxxxxx/xxxxxxxxx\nxx xxx\nxxxxxxxxx, $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
