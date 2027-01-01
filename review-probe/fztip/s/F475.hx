class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				final m: String = 'xxxxxxxxxxxxxx xxx xx\nxxxxxxxxxxxxxx xxxxxxxxx xxx xxxxx xxxxxxxxx xxxxxxxxx xxxxxxxxx xxxxx, '
					+ 'xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx/xxxxx/xxxxxxx '
					+ bar('a', 'b')
					+ 'xxxxxxxxxxxxxx xxxxxxx xxxxxxxxxxxxxx/$name xxxxxxx $name xxxxxxx xxxxxxxxxxxxxx xx $c'
					+ ' '; // why it is as long as it is here
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
