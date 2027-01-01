class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxx xx xxxxxxxxxxxxxx xxxxxxx xx/xxx, xx xxxxxxxxxxxxxx xxxxx xxxxxxxxx\nxx xxxxxxx/$c/$c'
			+ ', xxxxxxxxxxxxxx xxxxxxxxx $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
