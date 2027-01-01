class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxxxxxxx xxxxxxxxxxxxxx $name ${foo(a, b)}/$name xxxxx, xx/xxxxxxxxxxxxxx\nxxxxxxx, xxxxxxx\n'
				+ 'xxxxxxx xxx xxxxx xxxxxxxxx, xxxxxxxxx xxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
