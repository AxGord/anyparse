class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xx/xxxxxxx/xxxxxxxxx xx\nxxxxxxxxx/xxxxxxxxx xxxxxxx\nxx xxxxxxxxxxxxxx '
						+ bar('a', 'b')
						+ 'xxxxxxx xxxxxxxxx, ${name}\nxxxxx, $c, ${foo(a, b)} xxxxx xxxxxxxxx/xx ${name}\nxx xxxxxxx '
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
