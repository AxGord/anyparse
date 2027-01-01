class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		throw new Exception(
			'${name}\n${foo(a, b)}\n${foo(a, b)} xxxxxxxxx xx/xxxxxxx/xx/xxxxxxxxx, ${foo(a, b)} xx xxxxxxx xxxxxxxxx $c ${name}/${name} xxx/'
		);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
