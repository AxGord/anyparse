class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(x -> { a1(); b1(); }, name, '${name}\nxxxxxxxxx $c $c xx xxx\n${name} ${name} xxx xxxxx xxxxxxx, ${name}\n${name}\n${foo(a, b)} $c, xxxxx ${name}, $c ${foo(a, b)} ${name} ' + name); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
