class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add(
				'$name$name $c xxxxxxxxx/xxxxxxxxxxxxxx xxx xxxxxxxxx xxx\n$c/$name, $name $name, ${foo(a, b)}/xxxxxxx xxxxx\nxxxxxxx\n'
				+ 'xxxxxxx xxxxxxxxxxxxxx xxxxxxxxx ${foo(a, b)} xxxxxxxxxxxxxx '
			)
		else
			out.add('b'); // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
