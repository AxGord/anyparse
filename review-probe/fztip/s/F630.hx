class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'$name, xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx\n$name, xxxxxxxxxxxxxx, $c xxxxxxx\nxx, $c, ${foo(a, b)} $name, $name'
					+ ' xxxxx xxxxxxxxx\n'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
