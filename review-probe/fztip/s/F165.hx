class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxx ${name} xxxxxxxxx xxxxx xxxxxxxxxxxxxx/xxxxx xxxxx, xxxxx\nxxx xxxxx/xxx, xxx, ${foo(a, b)}/xxx, xxx ${foo(a, b)}\n'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
