class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$name\nxxxxx/xxx xxxxxxxxx xxx/xxxxxxx xxxxxxxxxxxxxx/xxxxxxxxxxxxxx xx, xxxxx xxxxxxxxxxxxxx/xx xxxxx xxxxx xxx xxx '
				+ 'xxxxxxxxxxxxxx/xx $name\nxxx xxxxxxxxxxxxxx $c xx/xx, xxxxx xxxxxxx, xxxxxxxxx xx xxxxxxxxx xxxxxxx/xxxxxxx '
				+ 'xxxxxxxxxxxxxx xx xxxxxxx/xxxxx/xxxxx $c xxxxxxxxx\nxx xxx/xx xxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxx $name\n'
				+ 'xxxxxxx xxxxxxx xxxxxxxxx xxxxx, xxx xxxxx xxxxx xxx\nxxxxxxxxx xxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxxxxxxxxxxxxx/xxxxxxxxx\nxxxxx\nxxx xxxxxxx xx\nxxxxxxxxx, xxxxxxxxx xxxxxxxxx $name\nxxx '
			)
		else
			out.add('b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
