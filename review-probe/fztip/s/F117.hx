class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxx xx xx xxxxxxx xxxxxxx\nxxxxxxx/xxxxxxxxx xx xxxxxxx xxx\nxxx xxxxxxx xxxxxxx\nxxxxxxx xxxxxxx xxxxxxxxx, xxxxx '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
