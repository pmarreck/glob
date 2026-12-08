# Argument boundaries and component traversal

Glob options belong before the first command or pattern. A leading `--`
ends glob option parsing. Command arguments after the command name, including
every spelling of glob's flags and a child's own `--`, remain child arguments.
In direct listing mode, misplaced flags are errors with a corrective hint;
leading `--` and `./-n` provide explicit ways to name option-like files.
This direct-mode choice was confirmed by the owner on 2026-12-08.

For bounded pathname patterns, enumerate a directory only when the next
component requires matching. Look up a literal component directly in each
surviving directory. Case-insensitive literal components require enumeration.
Use globlike for matching; conservative planning must not become another glob
parser. Preserve the existing full walk for recursive or complex patterns,
and preserve hidden-path and `.gitignore` policies and explicit overrides.

Acceptance: child argv probes and real grep preserve flags, direct listing
rejects misplaced flags, `--` supports literal flags, and kernel directory
traces show `*/leaf` and `*/deep/leaf` enumerate only the fixture root.
Adding unrelated descendants cannot increase those directory reads. Cover
wildcards after literals, case folding, hidden/ignored pruning, and the
recursive fallback too. The work bound is proportional to entries in required
wildcard directories plus one lookup per literal component per surviving
parent; it does not depend on unrelated descendants of those parents.
SIMD is deferred because the reported bottleneck is unnecessary filesystem I/O.

After shipment, notify dotfiles of the exact revision and behavior so its
store-search guard can update its mirrored traversal and option rules.
