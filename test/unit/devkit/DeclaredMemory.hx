package unit.devkit;

import devkit.MachineMemory;
import haxe.Exception;

/** The machine's memory as a test declares it. */
@:nullSafety(Strict) final class DeclaredMemory {

	/** What `body` answers with the machine's memory declared as `mib` (0: nothing bounds it), the declaration back as it was after. */
	public static function with<T>(mib: Int, body: () -> T): T {
		final before: Null<String> = Sys.getEnv(MachineMemory.VAR);
		Sys.putEnv(MachineMemory.VAR, '$mib');
		final answer: T = try {
			body();
		} catch (exception: Exception) {
			Sys.putEnv(MachineMemory.VAR, before);
			throw exception;
		}
		Sys.putEnv(MachineMemory.VAR, before);
		return answer;
	}

}
