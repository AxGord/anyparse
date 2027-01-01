class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxxxxxxxxxxx\nxxxxxxxxx\nxxxxxxxxx xxxxxxx\nxxxxx xxxxxxx\nxxxxx\n'
					+ 'xx xxxxxxxxx xx/xxxxxxxxxxxxxx, xxxxx xxxxx xxxxxxx/xxx xxxxxxxxxxxxxx xxx '
					+ 'xxxxxxx, xx/xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxx\n'
					+ 'xxxxx xxxxxxxxxxxxxx xxxxx, xxx\nxxxxxxxxxxxxxx\n$name'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
