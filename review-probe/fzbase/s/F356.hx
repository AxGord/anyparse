class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'${name}xxxxx xx $name xxxxxxxxx xxxxxxxxxxxxxx $name ${foo(a, b)} $name $name $c\n'
				+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx, xx xxxxxxxxx xxxxxxxxx '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
