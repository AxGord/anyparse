class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'${foo(a, b)} xxx xxxxxxx xxxxx\nxxxxxxx xxxxxxxxx xxx xxxxxxx $c xxx, xxxxxxxxxxxxxx/$name'
						+ '/xxxxx xxxxxxxxx xxxxxxx xxxxx xxx $c\nxxxxxxxxxxxxxx '
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
