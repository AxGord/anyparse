class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g('xxxxxxxxxxxxxx xxx/$c\nxxx, xx xxxxx\nxxxxxxxxxxxxxx/xxxxxxxxx ${name} xx, xxxxx ${foo(a, b)} ${name}/${foo(a, b)}, ', name, a);
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
