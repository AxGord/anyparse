class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxx, xxxxxxxxxxxxxx $name/xxxxxxxxx ${foo(a, b)} $name/xxx xxx xx xxx, xxxxxxxxxxxxxx\n$name $name'
				+ ' xxxxxxxxx xxxxxxxxxxxxxx xx\nxxxxx xxxxxxx $name xxxxxxx, xx xxxxx xx $name $name xx xxxxxxxxxxxxxx, xxx $name, xx, '
				+ '$name $c xxxxxxx xxxxxxxxxxxxxx '
				+ bar('a', 'b')
				+ 'xxx, xxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx, xx\nxxxxxxxxxxxxxx xxxxxxxxxxxxxx\nxxxxxxx xxxxxxx '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
