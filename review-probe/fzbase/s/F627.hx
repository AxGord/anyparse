class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = 'xxxxxxxxxxxxxx, ${foo(a, b)} $c/$name\nxxxxx xxxxxxx xxxxx\n$c xxx, $name/xxx\nxxxxxxx xxx ${foo(a, b)}'
			+ ' xxx xxxxxxxxx xxx, $name xxx $c/${foo(a, b)} xxx xxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx, '
			+ '${foo(a, b)} ${foo(a, b)} $name\n$name/xxx/xx '; // zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
