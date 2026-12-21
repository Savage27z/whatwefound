# Plugin shorthand names as an install primitive

A plugin ecosystem lets configuration name a plugin by shorthand: in eslint,
`sort-keys-fix` stands for `eslint-plugin-sort-keys-fix`, `@typescript-eslint`
stands for `@typescript-eslint/eslint-plugin`, `tailwindcss` in prettier means
`prettier-plugin-tailwindcss`. The shorthand is legitimate and documented.

The defect appears one layer down. A tool that consumes that configuration has
to turn the shorthand into a dependency spec, and the rule for doing so is a
prefix. When a resolver skips the prefix and fetches the **bare** name instead,
two things follow:

- If the bare name is unclaimed on the registry, any third party can claim it.
- Resolution happens inside a lint run, a build, or a CI job — the places that
  hold deploy keys, registry tokens and cloud credentials.

So an unclaimed bare name is not "typosquatting" and not dependency confusion
in the classic sense: nobody has to guess a name a developer might type. The
name is in the tool's own documentation and in thousands of configs; the only
question is who owns it on the registry.

Corpus record: `npm-2026-12-plugin-shorthand-resolution-rce`.

## What the tool answers

`tools/plugin_shorthand.py` scans a checkout for shorthand plugin identifiers,
applies the ecosystem's prefix rule to say what the name is *supposed* to be,
and asks the registry whether the bare name and the canonical name exist.

```bash
python3 tools/plugin_shorthand.py --selftest             # prefix rules, offline
python3 tools/plugin_shorthand.py --repo ~/src/target    # scan + query registry
python3 tools/plugin_shorthand.py --repo . --requires    # also the configs' own requires
python3 tools/plugin_shorthand.py --repo . --no-net --json out.json   # inventory only
```

It exits 1 when it found a claimable bare name, so it drops into a loop.

Two ecosystem rules matter and both are in the self-test: a scoped shorthand
`@scope/foo` means `@scope/eslint-plugin-foo`, a bare scope `@scope` means
`@scope/eslint-plugin`, and `eslint:recommended` style presets are not packages
at all. Getting these wrong produces false candidates, which is the usual way
this class of scan loses credibility.

## What a candidate is and is not

A 404 on the bare name is a **candidate**, never a finding. To be payable, the
same session has to show the resolver actually fetching that name:

1. Install the plugin through the tool with a network log or `--dry-run` and a
   lockfile diff. A new entry whose name is the bare shorthand is the proof.
2. Show that the installed package's code runs (install script, or a `require`
   at config load).
3. Only then is it "authored config leads to third-party code execution".

Reporting step 1 as step 3 is how supply-chain reports get closed as
informational. The corpus rule is the same everywhere: request, response,
control.

## Where the surface actually is

Scanning a handful of current checkouts is a useful negative result to record:
modern flat configs (`eslint.config.js`) import plugin objects and name them in
an object key, so the shorthand *string* is mostly a legacy-`.eslintrc` and
documentation artefact. The names still appear in:

- documentation and READMEs, which is what people copy;
- legacy `.eslintrc*` files, which is what prepared repositories still ship;
- other ecosystems' string-based config: stylelint, prettier, babel, postcss,
  remark — the same resolver mistake with the same consequence.

Which means the interesting target is not "a repo that uses shorthand" but
**the tool that resolves it**. When a target's tooling is public, the question
is: does it apply the prefix, and does it refuse a dependency that is not in
the lockfile?

## Fix

Resolve shorthand through the ecosystem's rule, require a lockfile entry for
every plugin, fail a build when a resolved dependency is not declared, and
forbid install-time scripts in CI. Treat a registry name appearing without a
lockfile as hostile until proven otherwise.
