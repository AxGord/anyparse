class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					'xx, $name/${foo(a, b)} $name xxx xxx ${foo(a, b)} xxxxxxx/$name xxxxxxxxxxxxxx, xxxxxxx\nxx ${foo(a, b)}/'
					+ '${foo(a, b)} xxxxxxxxxxxxxx\n$name',
					name, a
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
