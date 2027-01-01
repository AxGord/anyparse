class C {

	function f(name: String, a: Int, b: Int, c: Int, cond: Bool): Void {
		h('$c $c/${name}/xxxxxxx, ${name} xxxxxxxxxxxxxx ${name} ${name}/${name}, xxx ${foo(a, b)} ${name} xxxxxxx\nxxx\n${name} ${name}, xxxxxxx\n$c/$c ').then(() -> done(name), e -> fail(e, name));
	}

	function foo(x: Int, y: Int): Int return x + y;

	function bar(x: String, y: Dynamic): String return x;

}
