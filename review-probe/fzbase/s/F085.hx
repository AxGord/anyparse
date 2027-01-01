class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xx ${foo(a, b)} xxxxxxx xxx xxxxxxxxx/xxxxx xxxxxxxxxxxxxx xx xxxxxxx xxx/xxxxxxx, xxx/xxxxx/xxxxxxx xxx\n${name} xxx ${name} '
			: 'other';
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
