class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'${name}xxxxx/xxxxxxx $name $name, $name xxxxx, $c, xxxxx, $c xxxxxxxxxxxxxx, $name $c $name, xxxxxxxxxxxxxx xxxxx\n'
					+ 'xx xxx xxxxxxx xxxxxxx, ',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
