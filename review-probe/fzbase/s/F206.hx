class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		final m: String = cond
			? 'xxxxxxxxx xxx\nxxxxxxxxx xxxxx/xxxxx xxx/xxxxx/xxxxxxx, xx xxxxxxxxxxxxxx\n$name'
			: 'other'; // why it is as long as it is here
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
