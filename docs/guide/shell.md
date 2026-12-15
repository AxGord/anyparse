# Query shell scripts

`hxq` selects the `shell` grammar for `.sh` and `.bash` files. For an extensionless script, pass `--lang shell`.

```sh
hxq ast build.sh --depth 3
hxq ast build.sh --select 'If' --source
hxq ast build.bash --select 'Heredoc' --spans
hxq search 'printf ready' build.sh
hxq ast --lang shell ./configure --depth 3
```

The tree starts with `ShellList`. Select kinds such as `Simple`, `If` and `Heredoc` to inspect commands, branches and here-document declarations. With `--spans`, the `Heredoc` span locates the redirection and the following `Newline` span covers the deferred body and its terminator.

A single-command search pattern matches within a longer script, including inside a compound command. Quote the pattern at the calling shell so expansions reach `hxq` as written.

`hxq ast build.sh --writer-output` prints the generated writer's round-trip output to stdout. Query and writer commands read the script without executing it.
