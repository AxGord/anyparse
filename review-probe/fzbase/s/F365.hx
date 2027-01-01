class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxxxxxxxxx ${foo(a, b)} xxxxxxxxx\nxxxxx, ${name} xx xxxxxxx xxxxxxx xxxxxxx\n${name}, xxxxxxxxx ${name} xxxxxxxxxxxxxx xxx '
			+ bar('a', 'b'),
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
