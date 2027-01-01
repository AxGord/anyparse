class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: '$name xxxxxxxxx, xxxxxxx\n${foo(a, b)} ${foo(a, b)} xxxxxxxxx xxx, $c xxxxxxxxxxxxxx xxxxxxx, $c'
					+ '/xxxxxxxxxxxxxx xxxxx\n$name $c, xxxxx, xxxxxxxxx, xxxxxxx, xx\n$name xx xxxxxxxxxxxxxx ',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
