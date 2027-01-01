class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m = [
					name => 'xxxxx xxxxx xxx, xxxxx $name xxxxxxxxxxxxxx/xxxxxxx xxxxxxx xxx xxxxxxxxxxxxxx $c xxxxxxx\nxx xxxxxxx xxxxx '
						+ '$name, xxxxxxxxx $c xxxxxxxxx\nxxxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx xxxxxxx xxxxxxxxx '
						+ 'xxxxxxxxx\nxxxxxxx, xx\nxxxxxxxxx\nxxxxxxxxx xxxxxxx\nxxxxx/xxxxxxxxxxxxxx xxx\nxxxxxxxxxxxxxx $c'
						+ ', xxxxxxxxx xxx, xxxxx xxx, xxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx, xxxxxxxxx, xxxxxxxxxxxxxx, '
				]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
