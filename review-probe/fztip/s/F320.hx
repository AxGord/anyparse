class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxxxx xx/xxxxxxx\nxx\nxx\nxxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx xxxxx, xxx xxxxxxxxx xxxxxxxxxxxxxx '
						+ 'xxxxxxxxx/xx\nxxxxxxxxxxxxxx xxx xxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx\n'
						+ 'xxxxx xxxxx/xxxxxxxxxxxxxx, xxx/xxx xxx xxxxxxx xxxxxxxxx\nxxxxxxxxx xxx/xxxxx xxxxx/xxx xx xxxxxxxxx '
						+ 'xxxxxxxxxxxxxx/xxxxx xxx xxxxxxx/xx\nxxxxxxx xxxxxxx, xx, xxxxxxx xxxxxxxxxxxxxx, '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
