class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxxxxxxxxxxx\nxxxxxxxxx $c xxx, ${name} xxxxxxxxx ${name} xxxxx $c ${name}/$c/$c, xx xxxxxxxxx, ${name} xxxxxxxxx xxx, ${name}, '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
