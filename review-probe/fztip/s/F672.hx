class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'xxxxx xxxxxxx, xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxx\nxxx, xx\nxxxxxxxxx, xx, xxx, xxx/xxx xxxxxxxxxxxxxx xxx xxxxxxx\nxxx\n'
				+ 'xxxxxxx/xxxxxxxxxxxxxx/'
				+ bar('a', 'b')
			)
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
