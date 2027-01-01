class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xxx xxxxx xxx xxxxx xx\nxxxxx xxx/xxxxxxxxxxxxxx xxx/xxxxx xxxxxxxxxxxxxx\n'
				+ 'xxxxxxx xxx xxxxxxx xxxxxxxxxxxxxx/${foo(a, b)} xxxxxxxxx, $name, xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxx/xxx\n'
				+ 'xxxxxxxxx xxxxx/xxxxxxx xxxxxxxxxxxxxx xxx xxxxxxx, xxxxxxxxx\n'
				+ 'xxxxx, xxxxx/xxxxxxx, xx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxx xxxxx xxx xxxxxxxxxxxxxx xx/xxxxxxxxx\n'
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
