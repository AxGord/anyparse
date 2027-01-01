class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxxxxxx/xxxxxxx xx, xxxxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx/'
					+ bar('a', 'b')
					+ 'xxxxxxxxxxxxxx\nxx xx xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxxxxxxxxx/xxxxxxxxx xxxxxxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
