class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxx/$name xxxxxxxxx $name xxxxxxx xxxxxxxxx xxxxxxxxx xxxxxxx xxxxxxxxxxxxxx\n$name xxxxxxx xx xxxxxxx\n'
					+ 'xxx/xxxxxxx xx xxxxxxx xxxxxxxxxxxxxx $c xxxxxxxxx\nxxxxxxxxxxxxxx xxx/xx\nxx, xxxxx/xxxxx\nxxxxx\nxx\n'
					+ 'xxxxxxx xxxxxxx xxxxx\nxx xxxxxxxxx/xx xxxxxxx, xx xxx $name\nxxxxxxx/xxxxxxx xxxxxxxxxxxxxx xxx xxxxxxx\n$name'
					+ ' xxx xxx, xxxxx, $c xxxxxxx/xx xxxxxxx xxx, xxxxxxxxx/xxx, xxxxxxx xx/'
					+ bar('a', 'b')
					+ '$c/xxxxxxxxxxxxxx, xxx xxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx ${foo(a, b)} xx/$name, xxx '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
