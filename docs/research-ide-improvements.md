# IDE config research, 2026-12-13

Scope: Java/Spring + JS/TS on Neovim 0.12.4, Linux-first. Nothing here is
applied; this is a shortlist. Items already decided in `SUGGESTIONS.md`
(blink.cmp, claudecode.nvim, snacks, tether, difftsigns, oxlint, vim-matchup,
PMD, blink-cmp-deps) are not re-proposed; see the last section.

Evidence tags: **[runtime]** = run against this config on this machine,
**[source]** = read from the project's own repo or Neovim's shipped runtime,
**[code]** = read from this repo only.

## What the config already does well

Measured/read, not assumed: every plugin has an explicit load trigger and a
spec guards it (`tests/.../plugin_specs_spec.lua`); `nvim` with no file
starts in ~30ms (`--startuptime`, min of 8, to `NVIM STARTED`). jdtls is
heap-sized from RAM, Lombok-aware, with a Gradle toolchain workaround
(`ftplugin/java.lua:263-273`, `:310-330`); save-time formatting is async via
conform with a lint-fix toggle (`lua/config/format.lua`); spring-javaformat is
run through stdin; file-op refactors write to disk (`lua/config/file_ops.lua`);
build output goes to quickfix; `:checkhealth vim.deprecated` reports "No
deprecated functions detected" **[runtime]**. Gaps below are therefore small
and specific.

## Summary

| # | Candidate | Gap it closes | Cost (startup / maintenance) | Verdict |
|---|---|---|---|---|
| 1 | `nvim-treesitter-textobjects` (main) | No function/class/parameter text objects or structural motions | 0 at start if `keys`-loaded / one plugin, 4 keymaps groups | **adopt** |
| 2 | jdtls save actions + codegen prefs | Organize imports only on demand; generated code uses jdtls defaults | 0 / 3-5 settings lines | **trial** |
| 3 | `virtual_lines` for the current line | Long javac/ts messages truncated in `virtual_text` | 0 / native, 1 diagnostic option | **trial** |
| 4 | `vim-dadbod-ui` | No database client for JPA/Spring work | 0 (cmd-triggered) / 3 plugins + `psql`/`mysql` CLI per machine | **trial** |
| 5 | Move 3 specs to `mason-org/*` | Specs name a renamed GitHub org | 0 / 3 string edits | **adopt** |
| 6 | Defer 4 cosmetic BufRead plugins to `VeryLazy` | ~28ms off first paint with a file | 0 / per-plugin attach risk | **trial, only after a TTY measure** |
| 7 | `lemminx` for XML / `pom.xml` | No XML server at all | mason binary / GAV completion not reachable with it | **decline** (revisit) |
| 8 | `vim.lsp.on_type_formatting` | jdtls offers format-on-`;`/`}` | native / conflicts with spring-javaformat | **decline** |
| 9 | Early `vim.loader.enable()` | Startup | measured ~0 with a file | **decline** |
| 10 | lazy `rtp.disabled_plugins` | Startup | measured <2ms | **decline** |

---

## 1. nvim-treesitter-textobjects (`main`)

**Gap.** No structural text objects or motions. `grep -ri textobj lua` is empty
and `lazy-lock.json` has no textobjects/mini.ai. Editing Java/TS then means
`vip`/`V}`-style guessing for "this method", "this parameter", "this class".
Neovim 0.12 added `an`/`in`/`]n`/`[n` (treesitter node growth, LSP
selectionRange fallback), which covers incremental selection but not named
objects **[source]** `:help v_an`, `doc/news.txt:248,406`.

**Claim.** Provides `@function`, `@class`, `@parameter`, `@conditional`,
`@loop`, `@call`, `@comment` objects for `select` (`daf`, `vic`), `move`
(`]m`/`]c`-style) and `swap` (parameter reorder). The Java query defines
`@function.inner/outer`, `@class.inner/outer`, `@parameter.inner/outer`,
`@conditional`, `@loop`, `@call`, `@block`, `@return`; `tsx` inherits from
`typescript` (27-byte file) **[source]**.

**Source.** <https://github.com/nvim-treesitter/nvim-treesitter-textobjects>
(`main` branch; README targets nvim-treesitter `main`, which is what
`lua/plugins/treesitter.lua:4` already uses). Apache-2.0, last push
2026-09-03, 132 open issues, not archived (GitHub API, 2026-12-13).

**Risk.** README still carries an "experimental / nightly" warning for
treesitter integration. It was written for older Neovims; the config is already
on `main` + 0.12. Keymap collisions: pick `af/if/ac/ic/aa/ia` (no conflicts in
`lua/config/keymaps.lua`; `a`/`i` objects do not clash with `:A` or
`<leader>fa`). Does not depend on `master`-branch modules.

**Minimal change.** One spec in `lua/plugins/treesitter.lua`:
`{ "nvim-treesitter/nvim-treesitter-textobjects", branch = "main", keys = { ... } }`
with `select.lookahead = true` and `vim.keymap.set({"x","o"}, "af", ...)`
calling `require("nvim-treesitter-textobjects.select").select_textobject("@function.outer", "textobjects")`.
`keys`-triggered so it adds nothing to startup. Add a row to the
`plugin_specs_spec` expectation only if that test enumerates triggers.

**Not verified.** I did not load it against this config or measure its
first-use cost.

---

## 2. jdtls save actions and code-generation preferences

**Gap.** Imports are organized only by hand (`<F9>`/`<M-O>`,
`ftplugin/java.lua:423-429`); `sources.organizeImports` here sets thresholds
only (`:382-385`). Generated `equals`/`hashCode`/`toString` use jdtls defaults
because no `java.codeGeneration.*` key is set.

**Claim.** jdtls exposes `java.saveActions.organizeImports` and
`java.codeGeneration.{useBlocks, hashCodeEquals.useJava7Objects,
hashCodeEquals.useInstanceof, generateComments, insertionLocation,
addFinalForNewDeclaration, toString.*}` **[source]**
`Preferences.java:285, 519-560`. Save actions run server-side in
`textDocument/willSaveWaitUntil` (`SaveActionHandler.java:55-92`), and
Neovim 0.12's client sends `willSaveWaitUntil` on `BufWritePre` for servers
that advertise it (`runtime/lua/vim/lsp.lua:927`).

**Verified at runtime.** On this config's jdtls (fixture
`tests/fixtures/java-plain` copied to scratch) `server_capabilities.textDocumentSync`
is `{willSave=true, willSaveWaitUntil=true, change=2, save={includeText=true}}`
and `client:supports_method("textDocument/willSaveWaitUntil")` is `true`. So
the wire path exists with no client change.

**Not verified.** End-to-end behaviour. My attempt to see unused imports
removed returned zero edits, and an explicit `source.organizeImports` code
action on the same buffer also returned zero, so the scratch buffer set-up was
at fault and proves nothing either way. Do not adopt on the strength of this
section alone; try it on a real project.

**Source.** <https://github.com/eclipse-jdtls/eclipse.jdt.ls> (`Preferences.java`,
`SaveActionHandler.java`, `InitHandler.java:198-209`).

**Risk.** Interaction with formatters. A save action that reorders imports
runs in `BufWritePre`; a spring-javaformat project then runs its formatter
after write (`editor.lua:454`), and its import order may differ from jdtls's
(this repo already hit exactly this kind of loop with eslint vs the formatter,
`lua/config/format.lua:36-48`). Gate it off for spring-javaformat projects,
or leave it off.

**Minimal change.** In `ftplugin/java.lua` settings, e.g.
`saveActions = { organizeImports = true }` and
`codeGeneration = { useBlocks = true, hashCodeEquals = { useJava7Objects = true } }`.
`useBlocks` default is not stated in the source I read; confirm before relying
on it. A buffer-local `java.saveActions` toggle would reuse the
`lua/config/format.lua` pattern.

---

## 3. `virtual_lines` for the current line

**Gap.** `vim.diagnostic.config` uses `virtual_text = { prefix = "●" }` only
(`lua/plugins/lsp.lua:979-986`). javac and TS messages for generics or
overload mismatches are long; end-of-line virtual text truncates at the window
edge, and the fix is `<M-e>` for a float (`keymaps.lua:171`).

**Claim.** Neovim 0.12 has a `virtual_lines` handler; `{ current_line = true }`
shows the full message under the cursor line only, and the docs show the exact
`virtual_text = false` + `virtual_lines = { current_line = true }` pairing for
jump targets **[source]** `:help vim.diagnostic.Opts.VirtualLines`,
`:help diagnostic-on-jump-example` (`doc/diagnostic.txt:180-210, 706-720`).

**Risk.** Layout shift on the cursor line as you move (virtual lines push
text down); makes `<C-e>`/`scrolloff` feel different. Easy to toggle with the
doc's own `diagnostic-toggle-virtual-lines-example` keymap.

**Minimal change.** `virtual_lines = { current_line = true }` and keep or drop
`virtual_text`. Existing `]d`/`[d` already use `vim.diagnostic.jump`
(`keymaps.lua:169-170`), so the doc's `on_jump` variant is a drop-in.

---

## 4. `vim-dadbod-ui` (+ `vim-dadbod`, optional completion)

**Gap.** Nothing in `lazy-lock.json` talks to a database. Spring/JPA work
usually means checking rows and `EXPLAIN`s against a dev database in another
tool. `kulala.nvim` already covers HTTP; `dotenv.nvim` (`tools.lua:242`) is
already there and `vim-dadbod-ui` reads connections from env vars.

**Claim.** `:DBUI` drawer, queries run on `:w`, saved queries, bind
parameters, async execution, optional `vim-dadbod-completion`
**[source]** README. Lazy spec in the README is `cmd`-triggered.

**Source.** <https://github.com/kristijanhusak/vim-dadbod-ui> (MIT, pushed
2026-12-01, 100 open issues); <https://github.com/tpope/vim-dadbod> (Vim
licence, pushed 2026-01-07; stable by design); completion MIT, pushed
2026-10-24.

**Risk.** Needs the DB CLI (`psql`, `mysql`, ...) on `PATH` on each machine;
mason does not provide those. Credentials in connection strings: keep them in
`.env`, not `g:dbs`. Three more plugins to track.

**Minimal change.** One spec in `lua/plugins/tools.lua`, `cmd = { "DBUI",
"DBUIToggle", "DBUIAddConnection", "DBUIFindBuffer" }`, `init` sets
`vim.g.db_ui_use_nerd_fonts = 1` (the plugin reads globals at source time, as
`undotree` did, `SUGGESTIONS.md` #13).

---

## 5. Point three specs at `mason-org/*`

**Gap.** `lua/plugins/lsp.lua:15, 43, 57, 86, 138` name
`williamboman/mason.nvim` and `williamboman/mason-lspconfig.nvim`. The GitHub
API resolves both to `mason-org/mason.nvim` and `mason-org/mason-lspconfig.nvim`
(renamed org) **[source]** `gh api repos/williamboman/...` returned the
`mason-org` `full_name` (2026-12-13).

**Claim.** The old names work via GitHub's redirect today. A redirect is not a
guarantee: if the old account name is ever re-registered, `lazy` would clone
from the new owner. mason.nvim is Apache-2.0, last push 2026-06-19.

**Risk.** None functional: clone directory is the repo name, `mason.nvim`,
so `lazy-lock.json` keys and `stdpath("data")/lazy/mason.nvim` are unchanged.
Run `:Lazy` once to confirm no re-clone.

**Minimal change.** Five string edits; `mason-tool-installer` (`WhoIsSethDaniel`)
is not renamed and stays.

---

## 6. Defer cosmetic BufRead plugins to `VeryLazy`

**Gap.** Opening a TS file loads, before first paint, plugins that only
decorate: with their nested requires, lazy reported (headless, one run)
ufo 36.6ms, barbecue 20.3, vim-illuminate 17.6, colorizer 17.4,
indent-blankline 13.0, treesitter-context 11.2 **[runtime]**. Their specs use
`BufReadPost`/`BufReadPre` (`tools.lua:116`, `ui.lua:262, 299`,
`editor.lua:18`, `treesitter.lua:85`).

**Measured.** In a scratch config copy (`XDG_CONFIG_HOME`, real plugin data)
I changed ufo, indent-blankline, colorizer, illuminate and context to
`event = "VeryLazy"`. `--startuptime` to `NVIM STARTED` on a TS file, 9
interleaved runs each: min 299ms before, 271ms after; medians within noise
(312 vs 311) **[runtime]**. Real gain is at most ~10% and the spread is as
large as the effect.

**Why not simply adopt.** Headless never fires `VeryLazy`, so this measures
"removed from the first-paint path" and says nothing about whether each
plugin still attaches to the already-open buffer once loaded late (rainbow-delimiters
already documents that it cannot, `treesitter.lua:55-58`; barbecue cannot move,
it must precede `LspAttach`, `tools.lua:75-80`). That needs a real TTY check
per plugin.

**Verdict.** Trial only: measure to `UIEnter` in a TTY (as `SUGGESTIONS.md`
did) and check each plugin visibly attaches before adopting.

---

## 7. `lemminx` for XML / `pom.xml`

**Gap.** No XML server (`SUGGESTIONS.md` #7 recorded this). `pom.xml`
currently gets only the emmet server.

**Claim.** mason ships `lemminx` as a native binary
(`pkg:github/redhat-developer/vscode-xml@0.31.0`) and nvim-lspconfig has
`lsp/lemminx.lua` (`cmd = {"lemminx"}`, filetypes xml/xsd/xsl/xslt/svg)
**[source]**. That gives XSD-driven completion/validation for `pom.xml`.
The GAV (groupId/artifactId/version) completion that matters is a separate
extension, `lemminx-maven`, which must be on the server's *classpath*
(its README: "make sure the LemMinX-Maven extension is in the classpath")
**[source]**. vscode-xml warns that launching the binary while extensions are
installed will not use them (`xml.server.silenceExtensionWarning`)
**[source]**, which implies the native binary cannot load it. I read that as
"not reachable with the mason binary" but did not test it.

**Verdict.** Decline for now. Reaching GAV completion means a hand-run JVM
lemminx with an extension jar, i.e. a per-machine artefact outside mason.
The cheap half (schema validation) is small value. Revisit if you edit poms
by hand often. lemminx is EPL-2.0, pushed 2026-12-10; lemminx-maven pushed
2026-12-11.

---

## 8. `vim.lsp.on_type_formatting`

**Gap.** None strong. jdtls does advertise `documentOnTypeFormattingProvider`
(`;` first, `\n` and `}` more) **[runtime]**, and Neovim 0.12 has
`vim.lsp.on_type_formatting.enable()` **[source]** (`doc/lsp.txt:2592`).

**Why decline.** jdtls ignores the request unless `java.format.onType.enabled`
is true; the default is `false` (`Preferences.java:1009`, guard in
`FormatterHandler.java:413`). Enabling it means two competing formatters on
typing in spring-javaformat projects (jdtls vs the stdin formatter), the same
conflict item 2 warns about, for a benefit tab-indented Eclipse defaults
already mostly provide through `smartindent`.

---

## 9. Early `vim.loader.enable()`

**Gap claimed.** `init.lua` never calls it.

**Why decline.** lazy.nvim already enables it: `lazy/init.lua:61-62` aliases
`lazy.core.cache` to `vim.loader` when present, and
`performance.cache.enabled` defaults to `true` (`lazy/core/config.lua:194`),
so `Cache.enable()` runs at `lazy.setup`. The only uncovered modules are the
three `require`d before `lazy.setup`. Measured with `--cmd "lua vim.loader.enable()"`,
min of 8: empty buffer 34.0 -> 28.9ms, TS file 372 -> 381ms (noise) **[runtime]**.
If you want the ~5ms on the bare editor it is a one-liner at the top of
`init.lua`; it is not worth a changelog entry on its own.

---

## 10. lazy `performance.rtp.disabled_plugins`

**Gap claimed.** The list is empty (`init.lua:19-22` passes no `performance`).

**Why decline.** The built-in runtime plugins sourced here are `gzip`,
`tarPlugin`, `zipPlugin`, `netrwPlugin`, `matchparen`, `tutor` and friends.
Per `--startuptime` their self time is 0.01-0.12ms each (netrwPlugin 0.72ms
inclusive, matchit 0.84ms) **[runtime]**: under 2ms total. `matchit` is needed
(`SUGGESTIONS.md` vim-matchup entry relies on it). Not worth it.

---

## Declined / already covered

- **Decided in `SUGGESTIONS.md`, not re-proposed:** blink.cmp (#1, deferred),
  claudecode.nvim / tether.nvim (#2, #5), snacks.nvim (#3), difftsigns (#6),
  blink-cmp-deps (#7), oxlint (#14), vim-matchup, PMD, window numbers.
  `nvim-cmp` itself is not abandoned: last push 2026-11-05, MIT, 312 open
  issues, so the "deferred" verdict stands on its stated grounds.
- **Native 0.12 features that make a plugin unnecessary:**
  incremental selection (`v_an`/`v_in`, treesitter with LSP fallback;
  no need for a selection plugin); `textDocument/linkedEditingRange`
  (`lsp-linked_editing_range`) overlaps `nvim-ts-autotag`, which is already
  configured; `textDocument/documentColor` covers only servers that report
  colours (cssls, tailwind) whereas `nvim-colorizer.lua` also colours hex in
  any filetype, so swapping would lose coverage; `inline_completion` needs a
  server this config does not run.
- **`java.completion.filteredTypes`:** jdtls has a built-in default list
  (`Preferences.java`, `JAVA_COMPLETION_FILTERED_TYPES_DEFAULT`); no change.
- **Health:** `checkhealth vim.deprecated vim.treesitter vim.lsp lazy` shows
  only that lazy's luarocks/hererocks is absent. Harmless unless a plugin ever
  needs a rockspec; setting `rocks = { enabled = false }` silences it.

## What I could not verify

- Item 2 end-to-end (imports actually removed on save): the scratch
  Java buffer test was inconclusive, see that section.
- Items 1 and 3 and 4 were not loaded into this config; claims are from
  the projects' own README/source and Neovim's shipped `:help`.
- Item 6's first-paint effect in a real TTY (only headless `--startuptime`).
- Whether the native `lemminx` binary truly cannot load extension jars
  (inferred from vscode-xml's wording, not tested).
- The default value of `java.codeGeneration.useBlocks`, and whether the work
  repos would object to jdtls-organized import order.
- GitHub 403s: none hit. Numbers are from one machine (macOS arm64, warm cache);
  the config is Linux-first, so rerun the timings there.

Scratch files: `/Users/alexmukasa/.claude/jobs/497a1af5/tmp/`. `lazy-lock.json`
was checked clean (`git status --short` empty) after every headless run.
