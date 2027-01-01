class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'${foo(a, b)} ${name} xxxxxxxxx, xx, ${foo(a, b)}/xxxxxxxxxxxxxx\nxxxxxxx, ${name}, xxxxxxxxx/xx, ${foo(a, b)}, '
				+ bar('a', 'b')
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
