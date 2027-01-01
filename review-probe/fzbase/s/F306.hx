class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxx xx/xxxxxxxxx xxxxxxxxx, xxxxx, xxxxx '
					+ 'xxxxxxxxx, xxx/xxxxxxxxx xxxxx xxxxxxx\nxxxxxxxxx/xxxxxxx xxxxxxxxx\n'
					+ 'xxx xx/xxxxxxx, xxxxx/xxxxxxxxxxxxxx xx xxxxxxxxx xx, xxx xxxxx, xxxxxxxxxxxxxx xxxxxxx, ',
					name, a
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
