class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(x -> {
					a1();
					b1();
				}, name, 'xxxxx/xx xxx ${name} ${name} xxx ${name}/xxx\nxxxxxxx xxxxxxx/'
				+ bar('a', 'b')
				+ 'xxxxxxxxx, xx ${foo(a, b)}/xx xxx $c\nxx xxxxxxxxx xxxxx xxxxxxxxxxxxxx $c xxxxxxx xxxxxxx ');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
