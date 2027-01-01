class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxxxx/xx xxxxxxx xxxxxxx xxxxx\nxxxxxxx\nxxxxx xxxxx\n'
			+ 'xxxxxxxxx xxxxxxxxx xx xxx xxx xx/xxxxxxxxx, xxx/xxxxxxx xxx xxxxxxx xxxxx xx\nxxx/$name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
