class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond) {
			for (i in 0...3) {
				if (cond)
					out.add(
						'xxx $name xxxxxxxxxxxxxx, xx xx/${foo(a, b)}/xxxxxxxxxxxxxx xx\nxxxxxxxxx\nxxxxxxx/xx xxx xxxxxxx $name\n$c/'
						+ '${foo(a, b)}/$c $name\nxxxxxxx\nxx xxxxxxxxxxxxxx\nxxxxxxxxxxxxxx/${foo(a, b)}\nxxxxxxx xxxxx xx $name\n'
						+ 'xxxxxxxxx xxxxx\nxxxxxxx, $name xxxxxxxxxxxxxx '
					)
				else
					out.add('b');
			}
		}
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
