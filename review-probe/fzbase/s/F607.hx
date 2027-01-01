class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xx xxxxxxx xx, xx xxxxxxxxx xxx/xxxxxxxxxxxxxx/xxxxxxxxxxxxxx, xx/xxx\nxxx xxxxx xx\nxxxxxxxxxxxxxx, xx\nxxxxxxxxx\n'
			+ 'xxxxxxxxxxxxxx xxx xxxxxxxxx ${foo(a, b)} $name xxx\nxxxxxxxxxxxxxx/'
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
