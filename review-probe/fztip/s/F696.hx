class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				h(
					'xxxxxxxxx xxx/xxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xxx xxxxxxx xxxxx/xxx, xxxxxxx xxxxxxxxx xxxxxxxxx xxx xx xxxxx '
					+ 'xxx xxxxxxxxx xxxxxxxxx '
				).then(() -> done(name), e -> fail(e, name)); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
