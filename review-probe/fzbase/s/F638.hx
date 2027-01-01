class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxx\n$name ${foo(a, b)}\nxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxx xxxxxxxxxxxxxx/${foo(a, b)}'
			+ ', xxxxxxxxxxxxxx\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
