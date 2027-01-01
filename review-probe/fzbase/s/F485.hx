class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					[1, 2, 3, 4],
					name,
					'${foo(a, b)}/${foo(a, b)} xxxxxxxxx xxxxx xx xxxxxxxxx, $name xxx ${foo(a, b)} xxxxxxxxx, $name/$c $c'
					+ ' xxxxx, xxxxx, xxxxxxx/$name'
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
