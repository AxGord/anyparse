class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'${name} xx/xxxxxxx xxx\nxxx\nxxxxxxxxxxxxxx\nxx\nxxxxxxxxx ${name}\n$c ${foo(a, b)} ${name} xxx ${name} ${name} xxxxx xxxxxxx, '
			+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
