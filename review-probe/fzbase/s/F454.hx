class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxx xxxxxxx xx\nxxxxxxxxx, xxxxxxxxx/xxxxxxxxx xxxxxxxxxxxxxx $name ${foo(a, b)} xxxxx/xxxxxxxxxxxxxx, xx $c'
				+ ' xxxxxxxxx xx, $c xxx\nxxxxx xxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxxxxxxxx\nxx xxxxxxx xx xx xx xxxxxxxxx xxxxx $name xxxxxxxxx xxxxxxxxxxxxxx xxxxx/$c, '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
