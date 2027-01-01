class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxx xxxxxxx xxxxxxxxx, xxxxx xx ${name}, ${foo(a, b)} ${name}, xx/xxxxxxxxx\nxxx/xxxxx\n$c xxxxx/xxxxxxxxx, xxxxxxxxxxxxxx '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
