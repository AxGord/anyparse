class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxxxxxx xxxxxxxxxxxxxx xxxxxxx $name, ${foo(a, b)}\nxxx $c\nxx\n$name/$c/xxxxxxx ${foo(a, b)} xxxxxxxxxxxxxx\n$c xxxxxxxxx '
			+ '$name xxxxxxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
