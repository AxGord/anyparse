class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xxx/xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx xxx xxxxxxx, xxx xxxxx\n'
					+ 'xxxxx xxxxxxxxxxxxxx xxxxx xxxxx, xxxxxxxxx xxxxx/xxxxxxxxxxxxxx/$name\nxxxxxxxxxxxxxx\n$name'
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
