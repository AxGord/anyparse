# Query shell scripts

`apq` selects the `shell` grammar for `.sh` and `.bash` files. For an extensionless script, pass `--lang shell`.

```sh
apq ast build.sh --depth 3
apq ast build.sh --select 'If' --source
apq ast build.bash --select 'Heredoc' --spans
apq search 'printf ready' build.sh
apq ast --lang shell ./configure --depth 3
```

The tree starts with `ShellList`. Select kinds such as `Simple`, `If` and `Heredoc` to inspect commands, branches and here-document declarations. With `--spans`, the `Heredoc` span locates the redirection and the following `Newline` span covers the deferred body and its terminator.

A single-command search pattern matches within a longer script, including inside a compound command. Quote the pattern at the calling shell so expansions reach `apq` as written.

`apq ast build.sh --writer-output` prints the generated writer's round-trip output to stdout. Query and writer commands read the script without executing it.
