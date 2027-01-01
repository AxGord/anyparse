class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'$name xxxxxxxxxxxxxx\n${foo(a, b)} xxxxxxxxxxxxxx xx/$c\n${foo(a, b)} xxxxxxx\nxxxxx\n$c ${foo(a, b)} $c $name'
			+ ', xxxxxxxxxxxxxx/xxx $c xxxxxxxxxxxxxx\n'
			+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
