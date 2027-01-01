class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add('xxxxxxxxx, xx xxxxxxx, ${foo(a, b)} xxxxxxxxxxxxxx xxxxx\nxxxxxxxxxxxxxx ${foo(a, b)} xxxxx $c xxxxx ${name} ${name} ')
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
