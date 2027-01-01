class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'$name $name $name xxxxxxx, $name xx xxxxx $c $name/${foo(a, b)} xxx, ${foo(a, b)} ${foo(a, b)}\nxxx $name'
			+ ', xxxxxxx xxxxx xxxxxxxxxxxxxx '
			+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
