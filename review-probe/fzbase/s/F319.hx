class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxxxxxxxxx $c, xxxxx xx xx xxxxxxxxxxxxxx, xxxxxxxxx xx\n$name $name $name, $name\n$c xxxxxxxxxxxxxx $name/xxx $c\n$name'
				+ ', $c/xxxxxxx xxx xx/xx/xxxxx\nxxxxxxxxx, $name xxx xxxxxxxxx\nxxx/xx/$name xxxxxxxxxxxxxx\nxxxxxxxxx\nxx xx xx xxx $name'
				+ ' xxxxx xx xxxxxxxxx xxxxxxxxxxxxxx/$name/xxxxxxxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx xxxxxxx/xxxxxxxxx $name'
				+ ', xxxxxxxxxxxxxx xxxxx/xxx $name, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
