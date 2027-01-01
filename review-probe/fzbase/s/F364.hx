class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'$name xxxxxxx xx $name xxxxxxxxx $name $name xxxxxxxxx/xx\nxxxxxxxxxxxxxx/xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx\n'
			+ 'xxxxx, xxxxxxxxxxxxxx $name xxx $name $name $name xxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
