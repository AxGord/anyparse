class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxx xx xxxxxxxxx xx, xxxxxxx/xxxxxxxxxxxxxx xxxxxxx xxxxxxx xxxxx xxxxxxx/xxxxx xxxxxxxxx xxxxxxx\n'
				+ 'xxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxx xxxxxxx, ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
