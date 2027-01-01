class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				g(
					name, a,
					'$c, xxxxxxxxxxxxxx xxxxxxxxxxxxxx $c xxxxxxxxxxxxxx\nxxxxxxxxx $name xxxxxxxxx\nxxx xxxxx xxxxx xxxxxxx $name $name'
					+ '/xxxxxxxxxxxxxx ${foo(a, b)} xxxxxxx/$name xx, xxxxxxxxxxxxxx\n'
					+ bar('a', 'b')
					+ 'xxxxxxx xxxxxxxxxxxxxx xxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xx\nxxxxxxx\nxxxxxxxxx ${foo(a, b)} '
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
