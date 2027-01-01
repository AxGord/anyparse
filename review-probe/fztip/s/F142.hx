class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxx $name xxxxxxx $name\nxxxxxxxxxxxxxx $c $name xxxxx\n$name, xxxxxxxxx xxx, xxx xxxxx\n'
						+ 'xxxxxxxxxxxxxx, '
						+ bar('a', 'b')
						+ 'xxxxx\nxx xx\nxx xxxxxxxxxxxxxx xx, xx\nxxxxxxxxx xxx xxxxxxx xxxxxxxxx xxxxxxx\nxx xx ${foo(a, b)}/'
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
