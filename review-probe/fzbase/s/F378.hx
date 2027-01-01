class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxxxxxxxxxxx, xxxxxxxxx ${foo(a, b)} xxxxxxxxxxxxxx xxxxxxx xxx xxxxxxx ${foo(a, b)} xx/xx xxxxxxxxxxxxxx '
				+ '${foo(a, b)} xx/xx '
				+ bar('a', 'b')
				+ 'xxxxxxxxxxxxxx, xxx xxxxxxx, xx/xxxxxxxxx\nxxxxxxxxxxxxxx xxx xx xxxxxxx\nxxx\n$name xx ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
