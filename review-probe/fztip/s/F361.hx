class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'xxxxxxx/${foo(a, b)}, ${name} xxxxx $c ${name} xx, xxxxxxxxx xx/xxxxx/${foo(a, b)}/xxx xxx ${name} ${name}\n$c '
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
