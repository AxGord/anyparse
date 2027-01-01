class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxxxxxxx\nxxxxxxx, xxx xx xxxxx xx\nxxxxxxxxxxxxxx/xxxxxxx xxxxxxxxxxxxxx, xxx xxxxxxxxx, xxx\nxx xxxxxxx\n' : 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
