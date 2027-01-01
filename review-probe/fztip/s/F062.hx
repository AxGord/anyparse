class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				throw new Exception(
					'xxxxxxxxx\nxxxxxxxxx xxxxxxxxx xxxxx xx, xxxxx xx\nxxxxxxxxx\nxxxxxxx xxxxx xxxxxxxxxxxxxx\n'
						+ 'xxxxxxxxxxxxxx xxxxxxx xxx xxx xxxxx\nxxxxxxxxx xx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx xxx xx xx, xx xxxxx/xxxxx xxx '
						+ 'xxxxxxxxxxxxxx xxx, xxx/xxxxxxx/xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx '
						+ bar('a', 'b')
						+ '$name xxxxx xxxxxxx xx xxxxxxx xxxxxxx xxx xx $name xxx xx, xxxxxxxxxxxxxx xxxxxxx $name '
				); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
