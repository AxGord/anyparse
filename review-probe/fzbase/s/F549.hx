class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxxxxxx/xxxxxxx, xxxxxxxxxxxxxx xxxxxxx xxx, xxxxxxxxxxxxxx\n'
					+ 'xxxxx xxxxx, xxxxxxx/xxx xxxxxxxxxxxxxx/xxx xx xxx xxxxxxxxxxxxxx xxxxxxx/xxxxxxx, xxxxx/xx xxxxxxx '
					+ 'xxxxxxxxxxxxxx xxxxxxxxx xxxxx\nxx\nxx/xxxxxxxxx\nxx xxxxx/xxx xxxxxxxxxxxxxx xx/xxxxx\nxx, xxx xxxxxxxxx\n'
					+ bar('a', 'b')
					+ '${foo(a, b)}\n${foo(a, b)}\nxxxxx xxxxxxx xxxxxxxxxxxxxx $name xx xxxxxxx xxxxxxx/xxxxxxxxxxxxxx ',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
