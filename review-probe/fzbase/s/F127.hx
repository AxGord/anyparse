class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		g(
			name, a,
			'xxxxxxx ${name} xxx/xx\nxxxxx, xxxxxxx xxxxx xxxxx xxx\n${name}, xxx\n$c xxxxx xxxxx ${foo(a, b)}, xxxxx\nxxxxxxxxxxxxxx\n'
			+ bar('a', 'b')
			+ 'xxxxxxxxx, xxxxxxxxx\nxxxxxxx xxxxxxx xxxxxxxxx xxxxx xxx/xxx ${foo(a, b)}\nxxxxx xxxxxxxxxxxxxx '
		); // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
