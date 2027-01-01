class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxxxxxx xx\nxxxxxxx xxx xxx, xxxxxxxxxxxxxx\nxxxxx, xxx, xx xxxxxxx xx\nxxxxxxxxxxxxxx xx\n'
				+ 'xxxxxxx xxxxxxxxx xxxxxxxxx xx xxxxxxx xxxxxxx xx xxxxxxx/xxxxx/xx xxx, xxxxx xxxxxxx xxxxx, '
				+ name); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
