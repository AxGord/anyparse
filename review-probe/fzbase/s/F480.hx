class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx, xx xxxxxxxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxx xxxxxxx xxx xxxxx xxx\nxxx xxxxxxx/xxxxx\nxxxxxxx '
				+ bar('a', 'b')
				+ 'xxx/xxxxxxxxx xxx\nxxxxxxx xx xxxxxxx $c xxxxxxxxx xxxxxxxxx, xxxxxxxxxxxxxx ${name} xxxxx, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
