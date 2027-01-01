class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '${foo(a, b)} xxxxxxxxxxxxxx ${foo(a, b)} ${foo(a, b)} xx xxxxxxxxxxxxxx\nxx $name'
				+ ' xxxxxxxxx/xxxxx xxxxx xx, xxxxxxxxxxxxxx xxx, xxxxx\nxx/$name xx $name, xxxxxxx\nxxx xx $c, ${foo(a, b)}'
				+ '/xxxxxxx xx xxxxx xx xxxxxxxxx\nxxxxxxxxxxxxxx xxx, xxxxxxx xx xxxxxxx, xxxxxxx xxx/xx $c xxxxxxxxx xxx\nxxxxxxxxx\n'
				+ 'xxxxxxx xxxxxxx xxxxx xxxxx $name/${foo(a, b)} ${foo(a, b)} xxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx\n'
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
