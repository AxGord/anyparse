class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond ? 'xxxxxxxxxxxxxx\n${name} xxx, xx/${name} $c, ${name}/${name} xxxxxxx\n${name}\nxxxxxxx ${name}, xxxxxxxxx ${name} ${foo(a, b)} ' + name : 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
