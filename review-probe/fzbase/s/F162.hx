class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxxxxxx/$name/xxxxxxxxxxxxxx, $name, xxx\nxxxxx\nxxxxx\nxxxxxxxxx xxxxxxxxxxxxxx/xxxxx $c xxxxxxx xxx xxx $name '
					+ '$name, xxxxxxx xxxxxxxxxxxxxx, xx $c xxxxxxxxx/$c xxxxxxx xx, xxxxxxx xxxxxxx xxxxxxxxx, xx xxxxxxxxxxxxxx '
					+ 'xxxxxxx\n$c xxxxxxx $name/xx $c $name/$name ${foo(a, b)} ${foo(a, b)} xx $name ${foo(a, b)}/xxxxxxx $name'
					+ ', xxxxx\n$c, xxxxxxx xxxxxxxxx $name xx xxxxxxx, $name '
					+ bar('a', 'b'),
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
