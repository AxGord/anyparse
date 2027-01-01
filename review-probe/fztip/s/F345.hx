class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = cond
					? 'xx, xx $name\n${foo(a, b)} xxxxxxxxxxxxxx xxxxx\nxxxxxxx xx, xxxxxxxxx xxxxxxxxxxxxxx/xxxxx xxxxxxx '
						+ 'xxxxxxxxxxxxxx xxxxxxxxx/xxx\nxx, xxxxx\nxxxxxxxxxxxxxx, xxx xxxxxxx xxxxx\nxxxxx xxxxxxx xx xx xxx $c'
						+ ' xxxxx, xxx/xxxxxxxxxxxxxx, xxx xxxxxxxxx xxxxx/xx\nxxxxx xxx xx\nxxxxxxxxx, xxxxxxxxxxxxxx xxxxx xxxxxxx '
						+ 'xxxxx/xxxxxxxxxxxxxx xx xxxxxxxxxxxxxx $name/${foo(a, b)}, xx\nxx xxxxx/$c $name xxxxx/'
						+ bar('a', 'b')
						+ 'xxxxxxx xxxxxxxxxxxxxx/${foo(a, b)} xx xxxxxxx\nxxx xxxxx xxxxx xxxxx\nxxxxxxxxxxxxxx\nxxx, '
					: 'other';
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
