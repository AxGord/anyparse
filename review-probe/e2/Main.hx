enum T {
	A(v:Int);
	B;
}

@:nullSafety(Strict)
class Main {

	static function f(x:Int):Null<Int> {
		return x > 90 ? null : x;
	}

	static function arm(ts:Array<T>):Array<Int> {
		final out:Array<Int> = [
			for (t in ts)
				switch t {
					case A(v):
						final w:Null<Int> = f(v);
						if (w == null) continue;
						w;
					case _: continue;
				}
		];
		Sys.println(out.length);
		return out;
	}

	static function main()
		Sys.println(Std.string(arm([A(1), B, A(99)])));

}
