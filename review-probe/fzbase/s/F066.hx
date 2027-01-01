class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xx xxxxx, xxxxx\nxxxxx xxxxxxxxxxxxxx xxx $c\nxxxxxxxxx\n${foo(a, b)} xxx xxxxx\n${foo(a, b)}/$name xxxxxxxxx $name'
					+ ' xxxxxxx\nxx xxx xx ${foo(a, b)} ',
					name, a
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
