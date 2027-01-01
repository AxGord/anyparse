class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = '$c/$c ${foo(a, b)}/$c xxxxxxx ${name} ${name}/$c\nxxxxxxxxx xxxxx, xxxxxxxxxxxxxx xx xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx ' + name;
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
