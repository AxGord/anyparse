class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				items.push({
					name: name,
					doc: 'xxxxx xx xxxxxxxxx\nxxxxxxx xxxxxxx xxx, xxx xxxxxxxxxxxxxx/xxxxxxxxx/xxxxxxxxxxxxxx xxx, xxxxxxxxx '
					+ 'xxx/xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xx\nxxxxxxxxxxxxxx/xxxxx xxx xxxxxxx, xxxxxxx, xxxxxxx xxxxx, xxxxxxxxxxxxxx '
					+ 'xxx xxxxx, xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxxxx, xxx xxxxxxxxxxxxxx xxx xx xxx xx/xxxxxxx\nxx, xxxxxxxxxxxxxx\n'
					+ 'xxxxxxx xxxxxxxxx xx\nxxxxx xxx/xxxxx/xx xxxxxxx/xxxxxxxxxxxxxx xx\nxxxxx xxxxx\n',
					type: macro : Int
				});
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
