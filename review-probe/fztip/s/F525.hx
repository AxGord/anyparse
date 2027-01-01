class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxx, xxxxxxxxx xxxxxxx xxxxxxxxx/xxxxx xxxxxxxxx xx xxxxxxxxx\nxxxxxxx/xx, xxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx, '
						+ 'xxxxx xxx xxxxxxxxxxxxxx xxxxxxxxx, xxx xxxxxxx xxxxxxxxx xxxxxxx/xxx xxxxxxxxxxxxxx/xxx/xxxxx xxxxxxxxxxxxxx '
						+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx\nxxxxxxx xxxxxxx xx xx xxxxxxxxx xxxxxxx, xxxxx xxx xxxxxxxxx '
						+ 'xxxxx/xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxx, '
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
