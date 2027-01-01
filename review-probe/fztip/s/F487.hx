class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => '${name}xx\n$name xxx, $name xx xxxxxxxxxxxxxx, $c xxxxx ${foo(a, b)}/$name, $name $c ${foo(a, b)}'
				+ ' xx xx xxxxxxxxxxxxxx\n'
		]; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
