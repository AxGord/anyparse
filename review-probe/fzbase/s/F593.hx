class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxx, $c/xxxxxxx xxxxxxxxxxxxxx/xx xxxxx\nxxxxxxx\n${name}\n${name} xxxxxxx ${foo(a, b)}, ${name} xxxxx, xxx ${foo(a, b)}, '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
