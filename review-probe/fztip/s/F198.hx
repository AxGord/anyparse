class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'${foo(a, b)} xxxxxxxxx xxxxxxxxx xxx xx xxx xxxxxxx ${foo(a, b)} ${name} xxx\n${foo(a, b)} xxxxxxxxx\n$c xxxxxxxxx '
				);
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
