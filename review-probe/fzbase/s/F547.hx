class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'${foo(a, b)}, xxx/xxxxxxxxxxxxxx xxxxx/xxxxxxxxxxxxxx $name\nxxxxx\n$name, xxx xxxxxxxxx, xxxxxxxxx, $name'
					+ ' xxxxxxxxxxxxxx $c xxxxxxx xx/$name'
				); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
