class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '$name xx\nxxxxxxxxxxxxxx xxxxx, xxxxxxxxxxxxxx\nxxxxx xxxxxxx, $name xxxxxxxxxxxxxx ${foo(a, b)} $name $name\n'
				+ '${foo(a, b)} $name, xx xxx xx $name\nxxxxxxxxx/xxxxx\n$c $name '
		]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
