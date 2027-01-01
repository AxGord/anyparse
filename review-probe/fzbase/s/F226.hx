class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx, xx/xxxxx xxxxxxxxxxxxxx/$name $name xxxxxxxxx xxxxx xxxxxxxxxxxxxx xxxxxxxxx, ${foo(a, b)}/$name\n'
				+ 'xxxxxxxxx xx xxxxxxx/xxxxxxxxx xxxxxxx\nxxx, xxxxxxxxx $name xxxxxxxxxxxxxx '
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
