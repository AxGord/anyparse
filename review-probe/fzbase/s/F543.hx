class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xx xx/xxxxxxx/xxxxxxx xx/xxx/xxxxxxxxx xxxxxxxxxxxxxx, xx xxxxxxxxxxxxxx xxxxx xxxxxxxxx xxxxxxx xxx\n'
					+ 'xxxxx xxxxxxx xxxxx, xxx\nxxx xxx, xxxxxxx '
					+ bar('a', 'b')
					+ '$name xx/xxxxxxx\n$c/$c xxxxxxxxx\nxxxxxxx xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx, xxxxxxxxxxxxxx '
				).then(() -> done(name), e -> fail(e, name));
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
