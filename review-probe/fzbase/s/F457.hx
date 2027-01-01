class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxx/xx xxx xx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxx xxxxxxx $name xxx\n'
					+ 'xxxxxxx xxxxxxxxx, $name, xxxxxxxxx xxxxxxx\n'
					+ bar('a', 'b'); // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
