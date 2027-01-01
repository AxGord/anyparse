class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xx xx, xxx\nxxxxxxxxxxxxxx/xxxxx xxxxxxx xxx/xxxxx xxxxxxxxx/xxxxxxxxx xx, xxx/xxx '
						+ 'xxxxxxxxxxxxxx/xxx/xxxxxxxxx, xxxxx xxxxx\nxxxxxxxxx\nxxxxxxx, xxxxxxxxxxxxxx xxxxxxx, xxxxxxx xxx xxxxxxx '
						+ 'xx/xx xxxxxxxxxxxxxx xx xxxxx xxxxxxxxx xxxxxxxxxxxxxx xxx xxx\nxx, xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx '
						+ 'xxxxx, xxxxxxxxxxxxxx xxx xx\nxxxxxxxxxxxxxx\nxxxxxxxxx/xxx xxxxx xxxxxxxxx\nxxxxxxx, xxxxxxx xx\nxx xxx/'
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
