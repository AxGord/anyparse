class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'${foo(a, b)} $c xxxxx $name xxxxx $name xxxxxxxxx/xxx $name/xxxxxxxxxxxxxx ${foo(a, b)} xxxxx, xxxxxxxxx $c\nxxx $c'
				+ ' xxxxxxx xxxxxxx xxxxx xxxxxxxxxxxxxx\n${foo(a, b)} $name xxx xxxxx xxx $c xxxxxxx, xxxxx xxx xxxxx xx, xx\n$name\nxxx '
				+ '$name xxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
