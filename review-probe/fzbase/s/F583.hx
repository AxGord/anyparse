class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxx $name/$name xxxxxxxxxxxxxx\nxxx xxxxxxx ${foo(a, b)} xxxxxxxxxxxxxx, xxx, xxxxxxxxxxxxxx xx $c $name\n$name xx xxxxxxx '
			+ '$name xxxxxxx '
			+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
