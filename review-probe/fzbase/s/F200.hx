class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add('xxxxxxxxxxxxxx xxx xxxxx/$c\nxxxxxxxxxxxxxx xxxxxxxxx, xxxxxxx $c\nxxxxxxxxxxxxxx $c ${foo(a, b)}/${foo(a, b)}, $name')
		else
			out.add('b');
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
