class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxxxx xxxxxxxxx, ${foo(a, b)}, xxxxxxxxx $name $name xxxxxxxxxxxxxx, xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxx/xx xx\nxx $c'
				+ '\nxxx/$c xxx $name '
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
