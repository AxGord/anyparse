class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'xxxxx xxxxxxxxxxxxxx $name xxxxxxxxx xxxxxxx xx xxx/xxxxxxxxxxxxxx xxx, $name xxxxxxx\nxxxxxxxxxxxxxx/$c/xxxxxxx\n'
					+ 'xxx xxx $c\n${foo(a, b)}/xxxxx xxx xxxxxxx/xxxxxxxxxxxxxx/xxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
