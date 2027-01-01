class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxx, xxxxx\nxxx xxxxxxxxxxxxxx/xxxxxxx xxx, xxx\nxxxxxxxxx/xxx xxxxx/xxxxx\n'
				+ 'xxxxxxxxx, xxxxxxxxxxxxxx/xx, xxxxxxx xxx xxxxxxxxx xxx/xxxxx\nxxx\n'
				+ bar('a', 'b')
		];
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
