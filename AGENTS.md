# args.nvim - Agent Development Guide

## Project

`lua/args.lua` parses an argument vector with an `arg`-style specification
that is flat at each level. The module is a library, not a plugin: it calls no
Neovim API and does not print, exit, or read the host's arguments.

The public entry point is `cli.parse(spec, argv)`. The spec maps an option
spelling to a type, an array wrapping one type for repeated values, or another
spelling for an alias. A key that does not begin with `-` is a command name, and
its value is that command's spec. It returns a table whose keys are canonical
spellings, whose `_` field holds that level's positionals, and whose command key
holds a nested result. Invalid input raises a Lua error.

The parser does not model defaults, required options, help generation,
permissive mode, or stop-at-positional mode. The caller adds those in ordinary
code.

## Commands

The scripts are in `nvelope.json`, and [mise](https://mise.jdx.dev) installs the
tools they use, `nvl` included:

- `nvl run fmt` - format with `nvl fmt`
- `nvl run fmt:check` - check formatting
- `nvl run lint` - type-check with `nvl check`
- `nvl run test` - run the specs under Neovim 0.13.0
- `nvl run test:all` - run them on 0.12.6 and 0.13.0, as plain Lua
- `nvl run --neovim <version> test` - run the specs under one
  Neovim version, which `nvl` installs first
- `nvl run test:coverage` - run the specs with line coverage of `lua/args.lua`
- `nvl run ci` - `fmt:check` then `lint` then `test:all`

`nvl test` runs the specs, each file in a Neovim of its own, so the suite needs no
Lua, luarocks, or busted install. Run one spec file, or narrow by case name, with:

```sh
mise exec -- nvl test spec/args_spec.lua
mise exec -- nvl test --filter 'alias'
```

## Branches and releases

- `src` holds what people write. Work there, and open pull requests against it.
- `master` holds the releases, which is what users install. Each of its commits is
  a complete copy that `nvl publish` makes: Lua 5.1, with the vendored and generated
  files, and without the specs. Never commit to it by hand.
- The source uses syntax that only the LuaJIT of Neovim 0.13 and later loads: `const`,
  `?.`, `??`, `continue`, `+=`, ternaries (`a ? b : c`), and short functions (`x -> x.id`).
  A release is plain Lua, so `nvl run test:all` tests that on the older versions, with
  `--lower`. Three rules are easy to miss:
  - Nothing below a `const` in its block can declare its name again, not even a
    parameter. If something does, keep the `local`.
  - A short function returns its value. Write `|| -> do close() end` for a callback of
    one statement that must return nothing, and `function` for a longer one.
  - A method call in the middle of a ternary needs parentheses: `a ? (b:c()) : d`.
- `nvl publish <version> --dry-run` shows a release, and without `--dry-run` makes the
  commit and its tags. It does not push. Only the maintainer releases.

## Architecture

- **`lua/args.lua`** - spec validation, alias resolution, short and long
  option scanning, type conversion, and result assembly.
- **`spec/args_spec.lua`** - black-box tests. Each case passes a spec and a
  literal argument vector and compares the result or catches the error.
- **`nvl.test`** - the spec API and the assertions, which `nvl` supplies while it
  runs the specs. `describe`, `it`, and `assert` are locals, not busted globals.
  `assert.deep_equal` takes `(got, want)`.

The spec is built into `aliases`, `handlers`, and `commands` before parsing, and
each command spec is built the same way. Parsing is one pass over `argv` per
level. Long options use `--name`, `--name=value`, and `--name value`; short
options split `-abc` into one-character options. A value-taking short option must
be last in its group, and attached short values (`-oFILE`) are not supported. A
short number option repeated in one group counts its occurrences (`-nnn` stores
`3`). The result stores values under the canonical spelling, so an alias never
creates a second key. A command word selects the matching command spec, consumes
that word, and nests the child result under the command name. Options are not
inherited by child specs.

## Supported behavior

- Types: `boolean`, `string`, and `number`.
- Repeated values: an array wrapping one type.
- Aliases, resolved transitively to a canonical key.
- Long options, short options, and short groups.
- A repeated short number option counts its occurrences (`-nnn`).
- Subcommands: an unprefixed key holding a nested spec, selected by the first
  positional word.
- `--` terminator; a lone `-` is never an option.
- Negative numbers as values for number options.
- A strict option-like value guard for separate values.
- `_` always present at every level for that level's positionals.

The deliberate limits are listed in `docs/reference.md`; keep that list and the
code in sync.

## Conventions

- LuaJIT; do **not** use goto.
- `nvl fmt`: single quotes, no call parentheses for simple statements, 2-space
  indent, 100-column width, sorted requires.
- The source disables `need-check-nil` and `param-type-mismatch` because the
  spec is validated before parsing and the lookups cannot miss.
- Keep each spec level flat. Commands nest specs; do not add a general grammar,
  combinators, or backtracking.
- Validate the spec before parsing: option names, command names, type
  definitions, alias resolution, alias cycles, and nested command specs.
- Invalid input raises with a short message. Do not reintroduce a status flag.
- Keep the canonical-key rule: aliases write to the declared spelling.
- Do not add features the caller can write in ordinary code (defaults,
  requiredness, help).

## Test environment

The suite runs with `nvl test`, in Neovim's LuaJIT. The tests are
black-box: they exercise only `cli.parse`, so an internal refactor that keeps
the public result unchanged must keep the suite green.

## Documentation

The documentation follows the four Diátaxis modes:

- **`README.md`** - the tutorial and front door. Keep it learning-oriented.
- **`docs/how-to.md`** - task-oriented recipes.
- **`docs/reference.md`** - spec entries, result shape, argument forms, errors,
  and limits.
- **`docs/explanation.md`** - why the parser uses a flat spec at each level and
  what it deliberately leaves to the caller.

Do not put implementation rationale in the README or how-to guide; link to the
explanation instead.
