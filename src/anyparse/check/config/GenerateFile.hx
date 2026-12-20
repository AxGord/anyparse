package anyparse.check.config;

/** A file a declarative `generate` writes after its command: `path` against the config's directory, one line per entry of `lines`. */
@:peg typedef GenerateFile = { var path: String; var lines: Array<String>; }
