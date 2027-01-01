class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			'xxx, xxxxxxxxxxxxxx\n${foo(a, b)} xxxxxxxxxxxxxx, xxxxx xxxxxxx, xxxxx, xx xxxxx xxxxxxxxx/xxx ${foo(a, b)} $name'
			+ ' xxxxxxxxxxxxxx xxxxxxxxx xxx, xxx/xxxxxxxxxxxxxx ${foo(a, b)} xx xxxxx xx xxxxx xxxxxxx, xxxxxxx xx ${foo(a, b)}'
			+ ' xxxxx xxxxxxxxx xxxxxxxxxxxxxx ',
			name, a
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
