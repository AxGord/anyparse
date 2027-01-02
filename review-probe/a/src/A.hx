class A {
	public static function f(flags:Array<Bool>, box:Box, logs:Array<Log>, log:Log):Int {
		var n:Int = 0;
		for (k in [for (i in 0...3) log]) for (j in 0...flags.length) if (flags[j] && j > 0 && '' + k == '') n++;
		return n;
	}
}

class Log {
	final seen:Array<Bool> = [];

	public function new() {}

	public function toString():String {
		seen.push(true);
		return '';
	}
}

enum Box {
	Some(i:Log);
	None;
}
