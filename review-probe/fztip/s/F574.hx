class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxxxxxxxxx\nxxx/xxx xxxxxxx xxxxxxxxxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxx xxxxxxxxx xxx xxxxx/xxxxxxx, xxxxx\n'
						+ 'xxxxx/$c xxxxxxxxxxxxxx/xx xx\nxxxxxxxxxxxxxx, xxxxxxxxxxxxxx, xxx xxxxxxxxx xxxxxxxxx\nxxx $name'
						+ ' xxxxxxxxxxxxxx $name\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx xx ${foo(a, b)}/xxx/xxxxxxx xxxxx xxxxx xxxxxxxxxxxxxx '
						+ '${foo(a, b)}\n$c xxxxx xxx xxxxxxxxx $name xxx xxxxxxx\nxxxxxxxxxxxxxx xxxxxxx '
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
