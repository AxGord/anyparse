class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xx xxx xxx/xx xxxxxxx/${name}\n${name} xxx $c xxx\nxx/${foo(a, b)} '
					+ bar('a', 'b')
					+ 'xx ${foo(a, b)} xxxxx/xxxxxxx/xxxxxxx/xx, xxxxxxx ${name}, ${name} xxxxxxxxxxxxxx\n$c xxxxxxxxx, '
				).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
