class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g([1, 2, 3, 4], name, '${foo(a, b)} ${name} xxx xxxxxxxxx $c ${foo(a, b)}/xxx\nxxxxxxx '); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
