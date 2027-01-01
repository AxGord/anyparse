class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxx/xx/xxxxxxx, xx\nxxxxxxxxx/xxx, xxxxxxx, xxxxxxx/xxxxxxxxxxxxxx, xx '
						+ 'xxxxxxxxx, xx xxxxxxxxx xxxxxxx xxxxxxx xxxxxxxxxxxxxx, xxxxxxx\nxx xxxxxxxxxxxxxx '
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
