class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'$name xxxxx, $name, $name xxxxxxxxx xxxxxxx\nxxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx/$name'
			+ ', xxxxxxxxxxxxxx xxxxxxx xxx xxxxx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx $name'
			+ ' xx/xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxx xxx xxxxxxxxx\nxxxxx\nxxxxxxxxxxxxxx\nxxxxxxxxx\nxxxxxxx xx xxx xxxxx\n'
			+ 'xxxxxxxxx\nxxx/xxxxxxx xxx xxxxxxxxx ${foo(a, b)} xxxxxxxxx xxxxxxxxx ${foo(a, b)} xxx xxxxxxx/xx\nxxxxxxxxx, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
