class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add('xxx ${name} xxxxxxx/xx/xxxxx ${foo(a, b)}\nxx xxxxxxx ${foo(a, b)}, ${name}\nxx\nxxxxxxxxxxxxxx xxx/xxxxxxxxx ')
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
