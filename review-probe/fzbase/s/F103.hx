class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, '${name}xxxxxxx xx, xx, xxxxxxx\nxxxxx ${foo(a, b)}/xxxxxxxxx/${foo(a, b)} xxx xx\n${foo(a, b)}\nxxx\n'
				+ 'xxxxxxxxxxxxxx, xxx xxxxxxxxx xxx ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
