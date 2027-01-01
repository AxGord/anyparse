class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxxxxxxx xxxxxxxxx xxx xx xxxxxxxxx/xxxxxxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx, xxxxx, xxxxxxx '
						+ 'xxxxxxxxxxxxxx\nxx xxx, xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxx xxxxxxx xxxxxxx xxxxxxx xxx\nxx, xxx/xx xxx\n'
						+ 'xxxxxxxxx xxxxxxxxx xxxxx/xxxxxxxxxxxxxx xxxxxxx $name'
					: 'other'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
