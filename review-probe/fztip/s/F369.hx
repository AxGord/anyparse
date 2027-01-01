class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond ? '${name}xxxxx $c/xxxxxxxxx xxxxxxxxx xxx xxxxxxxxxxxxxx $c xx/xxx\nxxx/' : 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
