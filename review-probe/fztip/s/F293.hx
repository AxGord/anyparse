class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxx xx\nxx xxxxxxxxxxxxxx\nxxx/xxxxxxx\nxxxxxxx $name/xxxxxxxxx $name xxxxxxxxxxxxxx $name/$c, xxxxxxxxx $name '
					+ '$name xxxxxxxxx/$name '
					+ bar('a', 'b'),
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
