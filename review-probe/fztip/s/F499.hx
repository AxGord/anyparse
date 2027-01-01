class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxx/$name xxx/xxxxx xxxxx/xxxxx $name, xxxxxxx xxxxxxx xxxxxxxxxxxxxx $name xxxxxxxxxxxxxx xxxxxxxxx $name\n'
				+ 'xxxxxxx xxxxxxx, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
