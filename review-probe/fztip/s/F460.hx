class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxxxxxxxxx, xx $name xxxxx xxxxx $name/xx\n${foo(a, b)}, xxx/xxxxxxxxxxxxxx $c\nxxxxxxxxxxxxxx $name xxxxx, $name'
				+ ' xxxxxxxxxxxxxx xxxxx xxxxxxx xxxxx xxxxxxxxx, xxxxx, xxx\nxxxxxxxxx xxxxx/${foo(a, b)} $name xxxxxxxxxxxxxx $name $name'
				+ '\nxxxxx, xxxxx ${foo(a, b)}, $name/xx $name\nxxxxxxxxx, $name, xx/xxx/xx xxxxxxxxx xxxxxxx/xxxxxxxxxxxxxx\n'
				+ 'xxxxxxxxxxxxxx\n$name xx, xxxxx/$c $name'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
