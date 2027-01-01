class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxx, xxxxxxx xxxxxxxxx xxxxx xxxxxxxxx xxxxxxxxx/xxxxx xx\n$name xx/xxxxxxxxxxxxxx\n'
						+ 'xxxxxxx xxxxxxxxxxxxxx xxxxx ${foo(a, b)} '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
