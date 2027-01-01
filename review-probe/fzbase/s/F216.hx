class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		if (cond)
			out.add('xxx ${foo(a, b)} xxx, $c xxxxx xxxxxxx, ${name}/xxxxxxxxxxxxxx\n${name} ${name}/xx xx/xxx\nxxxxxxxxxxxxxx/xxx/')
		else
			out.add('b'); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
