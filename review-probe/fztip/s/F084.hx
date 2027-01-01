class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxxxx/xxxxxxx xxxxx xxx\nxxxxx xxx xxx xxx xxxxx, xxxxx xxxxxxxxx xxxxxxx xx\n'
					+ 'xxxxx xx, xxx xxxxxxxxx, xx xxx xxxxxxxxx xxxxxxxxx xxxxxxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
