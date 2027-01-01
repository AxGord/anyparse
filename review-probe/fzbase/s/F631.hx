class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			[1, 2, 3, 4],
			name,
			'${name}xxxxxxxxx $name, $c, xxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxx $c xxxxx $c, $c, xxxxxxxxx xxx $name'
			+ ', xxxxxxxxx xxx\n${foo(a, b)}\n$name $name/xxxxx $c, $name/xxx $c\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
