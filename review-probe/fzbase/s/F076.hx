class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'$name, xx/xxxxxxxxx xx, xxxxxxxxxxxxxx xxx/$name/xxx $name $name\n$name/xxxxxxxxxxxxxx, xxxxx xxx, $c\n'
					+ 'xxxxxxx, xxxxxxxxx $c $name xxxxxxxxx/$name, xxxxx\nxxxxx/xxx, xxxxxxx xx xx xx, xxxxx, xxxxxxxxxxxxxx $name/$name '
					+ '${foo(a, b)} xxxxxxx xxxxx '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
