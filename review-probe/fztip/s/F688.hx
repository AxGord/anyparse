class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'xx xx\nxxxxx, xxx/xxxxxxxxx $name/xxxxx\nxxxxx\nxxxxxxx\nxxxxxxx xx/xxxxx/xxxxxxx/xxx xxxxxxxxxxxxxx xxxxxxxxx, '
					+ 'xxxxx xxxxx\n$name xxx xxxxxxxxx\nxxx, xxxxxxxxx xxx\nxxxxxxxxx, '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
