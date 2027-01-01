class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m = [
			name => 'xxx/xxx, xxxxxxxxxxxxxx xxxxxxxxx xxx/xxx/xxxxxxx xxxxx xxxxxxx\n'
				+ 'xxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx xxxxxxxxxxxxxx/xxx/xxxxx $name $name\nxxx xxx\nxxxxx xxxxx xx xxxxx xx xxxxxxxxxxxxxx '
				+ 'xxxxxxxxxxxxxx\n$name\nxxxxxxxxxxxxxx $name\n$name $name\nxxx $name $c, xxxxx xxxxxxxxxxxxxx\nxxxxxxx, xxxxxxxxx, xxx '
				+ '${foo(a, b)} xx xxxxxxxxx xxxxxxxxxxxxxx/xxxxxxx xxxxxxx/xxxxxxx xx\nxx\nxxxxx, xx '
		]; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
