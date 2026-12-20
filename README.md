# glob

[![Mechatron Prime CI](https://img.shields.io/endpoint?url=https%3A%2F%2Fthelio-nixos.tail66c90.ts.net%2Fbadges%2Fglob.json&style=for-the-badge)](https://thelio-nixos.tail66c90.ts.net/mechatron-prime/)

## Why make globbing explicit?

I think it was a mistake to make shells expand wildcards by default.
Type `echo *.jpg` in a directory full of JPEGs and `echo` never sees the
pattern. The shell has already replaced it with filenames. I use `set -f`
to turn that off and `glob` to say exactly when I want expansion.

## The early Unix name

In 1971, the [First Edition Unix shell](https://www.tuhs.org/cgi-bin/utree.pl?file=V1%2Fman%2Fman1%2Fsh.1)
automatically called `/etc/glob` when it saw `*` or `?`.
[The 1972 manual](https://www.tuhs.org/cgi-bin/utree.pl?file=V10%2Fdist%2Fman%2Fv3%2Fman7%2Fglob.7)
describes how that program expanded the arguments and ran the command.
[V6 still called it](https://www.tuhs.org/cgi-bin/utree.pl?file=V6%2Fusr%2Fsource%2Fs2%2Fsh.c).
By [V7](https://www.tuhs.org/cgi-bin/utree.pl?file=V7M%2Fdoc%2Fbeginners%2Fu2), the shell handled expansion itself.
This tool borrows the old name and puts you in charge of calling it.

## Try it

In this photo tree, `**/` reaches every depth and `{jpg,png}` selects
two extensions. `glob` sorts the paths and skips hidden and gitignored files
by default.

```console
$ glob --mute '**/*.{jpg,png}'
cover.jpg
photos/film/02.jpg
photos/lake.png
```

Drop `--mute` to see the exclusion summary on stderr. To pass each photo as
one argument, run `glob printf '<%s>\n' '**/*.{jpg,png}'`. Quote patterns so
your shell leaves them for `glob`.

[Try the pattern on a sample photo tree](https://pmarreck.github.io/glob/README.html).

A shallow pattern reads only one directory. In a [Linux amd64 measurement](docs/traversal-performance.md),
`mecha*` returned eight paths in 2.5 ms on one core, down from 11.6 seconds
when the CLI walked every subdirectory. Recursive patterns still descend.

## Use the matcher in your app

Both this CLI and the browser demo use [**globlike**](https://github.com/pmarreck/globlike),
a Zig library for matching patterns against path strings. [See the Zig example](https://github.com/pmarreck/globlike#matching)
to compile a pattern once with `globlike.compile` and call `pattern.matches` for
each path. Your application supplies the paths. The `glob` CLI handles
directory traversal, brace expansion and running commands.

For C and C++ callers, globlike 0.4.0 adds a [versioned C API](https://github.com/pmarreck/globlike/blob/yolo/docs/c-api.md).
The [C example](https://github.com/pmarreck/globlike/blob/yolo/examples/match.c)
shows how to compile a pattern, match paths and free the handle. Link the
static libraries with `-lgloblike -lpcre2-8` and the matching target C runtime.

## Install

Run without installing:

```console
nix run 'git+https://github.com/pmarreck/glob?ref=yolo' -- '*.jpg'
```

Install into a Nix profile:

```console
nix profile install 'git+https://github.com/pmarreck/glob?ref=yolo'
```

Use the Git URL above for a build revision. Archive sources without a commit
count report `unavailable` for `--version`.

For development, `nix develop` supplies Bash, Zig, LuaJIT, Node.js, and ShellCheck. Nix
is the reproducible build environment, not a runtime dependency: the Linux
package is a static native executable with `globlike` and PCRE2 linked into it.
It needs no Bash wrapper, sidecar engine, Nix installation, or `/nix/store`
path to expand patterns. It does not depend on Peter's dotfiles or carry a
second glob parser or translator.

## Usage

```text
glob [OPTIONS] PATTERN...
glob [OPTIONS] COMMAND [ARG...]
```

Put glob's options before the first command or pattern. A leading `--` ends
glob's options. All flags after a command name belong to that command:
`glob --mute grep -i -n foo '*.txt'` preserves grep's `-i` and `-n`.
In direct listing mode, misplaced flags are errors: write `glob -n '*.md'`,
not `glob '*.md' -n`. To name an option-like file, use `glob -- -n` or
`glob ./-n`.

Options:

- `-i`, `--ignore-case`: case-insensitive matching.
- `--dotglob`, `--dotfiles`: include hidden files.
- `--all`: include both hidden and gitignored paths.
- `--hidden`: alias for `--dotglob` and `--dotfiles`.
- `--gitignore`, `--gitignored`: include paths excluded by `.gitignore` files.
- `--mute`: silence exclusion summaries; errors and child stderr remain visible.
- `--batch`: split command execution into ARG_MAX-safe chunks.
- `--dry-run`, `--debug`: print the expanded command without running it.
- `--double-quote`: quote each newline-separated result and escape `"`.
- `-n`: emit shell-escaped results separated by spaces.
- `-0`: emit NUL-separated results.
- `-h`, `--help`: show command help.
- `--version`: print the compiled `REV` build revision (`rN-abcdef`).
- `--about`: show version and immutable compiled platform/ABI identity.

Patterns support `*`, `?`, bracket expressions, `**`, `%r{...}` inline regex
excerpts, quoted brace expansion, and extended globs such as
`@(*.jpg|*.png)`. Non-matching patterns are omitted. Direct mode
exits 1 if nothing matches. Command mode preserves the caller's argument order
while sorting each pattern's matches with `LC_ALL=C`.

Hidden paths and `.gitignore` exclusions are respected by default. Directories
excluded by either policy are pruned before reading their contents. A pattern
that explicitly names a hidden component can still access it.

Use `--hidden` (also `--dotglob` or `--dotfiles`) for hidden paths,
`--gitignore` or `--gitignored` for gitignored paths, and `--all` for both.
These switches are independent. Private option state in a parent Bash process
does not cross the native executable boundary.

After results or child-command execution, one `glob: ` summary on stderr reports
unique excluded matching entries and pruned directory frontiers, with the
override needed to include them. A pruned directory counts once: descendants
are not scanned merely to count missing matches. `--mute` suppresses this
summary without changing results or silencing errors. The note is dim and italic
when stderr is a terminal, and plain when redirected or piped. `NO_COLOR` and
`TERM=dumb` also disable styling. All exclusion reasons share one mute hint.
Child stderr is passed through unchanged; every line generated by glob itself
starts with `glob: `.

Ignore rules come from ancestor and nested `.gitignore` files, with nested
repository boundaries, last-rule precedence, negation, directory-only and
anchored patterns. Rule evaluation does not consult Git's index: like a file
finder, it applies patterns even to tracked files. Rules also work outside Git
repositories. Global Git configuration, `.git/info/exclude`, `.ignore`, and
`.fdignore` are not read. See [Git's pattern reference](https://git-scm.com/docs/gitignore).
Git is used only as a differential test oracle, never as a runtime dependency.

Paths containing newline characters are not supported. Use `-0` when ordinary
whitespace or shell punctuation makes newline-separated output inconvenient.

[`cols`](https://github.com/pmarreck/cols) is Peter's companion command for
explicitly selecting fields from line-oriented output.

## Development

```console
./test          # isolated CLI characterization suite
./build         # Nix package and publish the native host command
./build --test  # every Nix flake check
```

Build the self-contained browser guide with `nix build .#pages -o .nix-out/pages`.
Open `.nix-out/pages/README.html` in a browser or run `node tests/pages/browser.mjs`
with Chromium installed. The page uses the same matcher and brace expansion
as the native command. The Elm guide accepts patterns and editable sample
paths. It cannot run commands or read your files. `./test` runs elm-format,
Elm tests and elm-review offline in Nix, then compares the embedded WebAssembly
with native results.

The standalone suite was ported before the implementation. It runs the exact
packaged executable, checks Linux static linkage and absence of Nix-store
references, and covers pattern
sets, command ordering, recursive and extended patterns, hidden files, case
folding, all output formats, dry runs, help, and the absence of a `compgen`
dependency.

Ordinary pathname globs start at a literal directory prefix and expand one
component at a time. Wildcards enumerate matching parent directories; literal
components use direct lookups. `glob 'mecha*'` reads the current directory
once, and `glob '*/leaf'` also reads only that directory, then probes `leaf`
in each surviving parent. Case-insensitive literal components require directory
enumeration. Recursive patterns, regex excerpts and complex separator syntax
retain the conservative walk. Linux tests inspect kernel directory syscalls
and compare results with Bash to enforce the work bound; see
[performance evidence](docs/traversal-performance.md).

The exclusion suite additionally checks results against `git check-ignore`
and verifies that hidden and gitignored subtrees are never enumerated by
default. Override, summary-count, command-stderr, and `--mute` cases all run
through `./test` and the Nix check.

Licensed under the [MIT License](LICENSE).
