class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = '${name}xxxxx xx xxxxx xxxxx xxxxxxxxx xxxxx\nxxx xxxxxxxxx\n'
					+ 'xxxxxxxxxxxxxx xx xxxxxxx xxxxxxx xx xxx, xxxxxxxxx\n'
					+ 'xxxxxxxxxxxxxx xxxxx/xx/xxxxx xx\n'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
