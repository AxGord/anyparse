class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxxxxxx $name\n${foo(a, b)} $name xxxxxxx xxx\nxxxxx, $c/xxxxxxxxxxxxxx/xxxxxxx, xxx xx, xxxxxxxxx $name'
						+ '/xxx xxxxxxxxx xx\n$name\nxxx xxxxxxxxx/xxxxxxxxxxxxxx xx, xxxxx $name '
						+ bar('a', 'b')
				]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
