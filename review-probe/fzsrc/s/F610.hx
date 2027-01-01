class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception('${name} ${foo(a, b)} xx/xxxxxxx\n${name} xxxxxxxxx ${foo(a, b)} ');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
