class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xx\nxxxxxxxxx xx $c, xxxxxxxxx, ${foo(a, b)} xx $c/$name xxxxxxxxx xxxxx/xxxxxxxxx, xx ${foo(a, b)}, $name/$name'
					+ ' xxx $name/xxxxxxx/xxxxxxxxx ',
					name, a
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
