class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xxxxxxx $c xxxxxxxxxxxxxx xxxxx, xx\n${foo(a, b)}, xxxxxxxxxxxxxx xxxxxxx xxx xxx\nxxxxx\n$c $name'
					+ ' xx xx/xxxxx xxx xxx $name, xxxxx xxxxxxxxxxxxxx/$name xxx xxxxxxxxx $c\n$name xxxxxxxxxxxxxx\nxxxxx\n'
					+ 'xxx xxxxxxx, xxx xxxxxxx xxxxx, xxxxxxxxxxxxxx xxxxxxx\n',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
