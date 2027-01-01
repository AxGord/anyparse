class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxxxxxxx ${foo(a, b)} $c\nxxxxxxxxxxxxxx xxxxxxx, xxx xxxxxxxxxxxxxx xxxxxxxxx, xxx, xxxxx, $c ${foo(a, b)}'
				+ ', xxxxxxx xxx ${foo(a, b)}\n'
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
