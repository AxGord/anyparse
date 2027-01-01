class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? '$name${foo(a, b)} xxxxxxxxxxxxxx/xxxxx/$c xxxxx/xx, xxxxx xxx ${foo(a, b)}\nxxxxxxx xxx/xxxxxxxxxxxxxx $name xxxxxxx/$c\n'
				+ 'xxxxxxx xxxxx, xxxxxxxxxxxxxx, $name'
				+ ', xxxxx, xxx xxxxxxxxx xx xxxxxxx xxx xxxxx/xxxxxxxxxxxxxx, xxxxx xxx xxxxx xxxxxxxxx/xxxxxxxxx ${foo(a, b)} '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
