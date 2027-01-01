class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'${foo(a, b)}/$name, $c $name ${foo(a, b)}, $c, $name $c $name\nxxxxx xx xxxxxxxxx/xxxxxxx xxxxx xx $name\n$name '
					+ '$name '
				).then(() -> done(name), e -> fail(e, name)); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
