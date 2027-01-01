class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxx xxxxx/xxxxx xxxxxxx, xxxxxxx xxxxxxxxxxxxxx xxxxxxx, xxxxx\nxxxxxxxxxxxxxx xxxxxxx xxxxxxxxx xxxxx '
				+ 'xxxxxxxxxxxxxx\nxxxxx xxxxxxx, xxxxxxxxx xxx/xxxxxxxxxxxxxx/xx, xx xxxxx xxxxxxxxx xx xxxxxxxxx/xxxxx '
				+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xx\nxxxxxxxxx\nxxxxxxxxxxxxxx, xxxxxxx/xxxxxxxxx xx xxxxxxxxx, xxxxxxxxx xxxxxxx '
				+ 'xxxxx xx/xxx\nxxx xx xxxxxxxxxxxxxx\nxx\nxxx\nxx, xxxxxxxxxxxxxx\nxx xx/xxxxx xxxxxxxxx $name');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
