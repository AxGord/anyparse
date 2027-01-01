class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx, xxxxxxxxx, xxxxxxxxx xxxxx\nxxxxx\n'
						+ 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx, xx xxxxxxxxxxxxxx/xx xxxxx, xxxxxxx xxxxxxxxx/xxxxxxx xxx\n'
						+ 'xx xxxxx xxxxxxxxx xxxxx xxx xx, xxxxxxx, xxx/xxxxx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxx/xxxxxxxxx $name'
					: 'other'; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
