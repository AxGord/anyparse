class Main {
	static function f(flags:Array<Bool>):Int {
		for (i => flag in flags) if (flag && flags[i + 1]) return i;
		return -1;
	}

	static function main()
		trace(f([false, true, true]));
}
