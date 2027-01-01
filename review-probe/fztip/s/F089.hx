class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xx xxxxxxxxx, xxxxx xxxxx xxx, xxxxxxxxx\nxxxxxxxxxxxxxx/xxxxxxxxxxxxxx/${foo(a, b)}\n'
						+ 'xxxxxxx xxxxxxxxxxxxxx xx xxxxxxxxx xxxxxxxxxxxxxx/'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
