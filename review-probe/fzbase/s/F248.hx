class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'${name}xxxxxxx, xxxxxxxxx/xx xxxxxxxxxxxxxx/xxxxxxx xxx xxx xxxxx xxxxxxxxxxxxxx, xxxxx $name'
				+ ' xxxxxxxxx xxx/xxxxxxxxx/xxx xxxxx $name '
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
