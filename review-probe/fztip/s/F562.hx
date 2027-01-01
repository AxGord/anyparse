class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxx\nxxxxx xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx xxxxxxxxx xxxxxxxxxxxxxx xxx/xxxxxxxxx/xxxxx '
					+ 'xxx xx, xxxxxxxxx xxxxxxxxx xx\nxxx/xxxxxxxxx/xxxxxxxxx xxxxxxx xxx/xxxxxxxxx, xx\nxx xx xxxxxxxxxxxxxx xx\n'
					+ 'xxxxxxxxxxxxxx xxx xxx xxxxxxxxxxxxxx xxxxxxx/xxxxx, xx, xxxxxxx xx/xxxxx xxxxx\n'
					+ 'xxx xxxxxxxxxxxxxx xxxxxxx xxxxxxx xxx xx\nxxxxxxxxx, xxx xxxxxxxxx xxx xxxxxxx xxxxx, xxxxxxxxxxxxxx '
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
