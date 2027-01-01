class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxx\nxxxxx xxxxxxx\nxxxxxxx xx\nxxxxx xxxxxxxxxxxxxx\n'
						+ 'xxxxxxxxx/xxxxxxxxxxxxxx xxxxx xxxxxxxxx, xxx/xxx xxx xx/xxxxxxxxx\nxxxxxxx\nxxxxxxxxxxxxxx xxx xxxxxxx xxx '
						+ 'xxxxx xx, xxxxxxxxx/xxxxxxxxx xxxxxxxxx xxxxxxx\nxxxxx xxx/xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx\n$name'
				];
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
