class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '$name$c\n$name xxxxx ${foo(a, b)}\nxxxxx $c $c, $c xxxxxxx\n${foo(a, b)}, '
		]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
