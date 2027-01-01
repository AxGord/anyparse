class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'$name\n$name xxx xxxxxxxxxxxxxx\n$c xxxxx ${foo(a, b)} xxxxx xx xxxxxxx\nxxx $c xx, xxxxxxxxx $name'
					+ ' xxxxxxxxxxxxxx xxxxxxxxxxxxxx $c xxxxxxx '
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
