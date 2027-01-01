class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxxxxxxx/${foo(a, b)} xxxxx/${foo(a, b)}, xxxxx\n${foo(a, b)}/xxx/${foo(a, b)} xxx xxxxx\n$name xxxxxxx $name'
				+ ', xxxxxxx/'
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
