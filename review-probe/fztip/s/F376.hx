class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxx/${name}/${name} ${foo(a, b)}\n$c ${name} xxxxxxxxxxxxxx '
					+ bar('a', 'b')
					+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx\nxxxxxxx/$c xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, $c xxxxxxxxxxxxxx '
				).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
