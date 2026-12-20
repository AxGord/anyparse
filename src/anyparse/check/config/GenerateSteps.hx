package anyparse.check.config;

/**
 * The declarative form of a `compilerOracle` entry's `generate`: the steps apq performs itself, so a generation needs no
 * shell and reads the same on every host. In order: each of `needs` must pass, every path of `clean` is removed and made
 * again as an empty directory, the program `run` names starts with its arguments (no shell), every file inside a `clean`
 * directory that lies under no directory named in `keep` is deleted, and each of `write` is written. `hosts` (`mac`,
 * `linux`, `windows`, `bsd`) lists the systems whose generation produces the declared target; elsewhere the configuration
 * is skipped. Paths are as declared, against the config's directory. Its compact JSON is the generation's identity: a
 * changed step regenerates like a changed command line.
 */
@:peg @:schema(anyparse.grammar.json.JsonFormat) @:ws typedef GenerateSteps = {
	var run: Array<String>;
	var clean: Array<String>;
	var keep: Array<String>;
	var write: Array<GenerateFile>;
	var hosts: Array<String>;
	var needs: Array<GenerateNeed>;
}
