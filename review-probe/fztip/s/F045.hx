class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxxxx, $c, xxx/xxxxxxxxxxxxxx/$c\n$name, ${foo(a, b)}\nxxxxx xxxxxxxxx\n${foo(a, b)}'
					+ ', xxxxx/xxxxxxxxxxxxxx xxxxxxx, ${foo(a, b)} $name/'; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
