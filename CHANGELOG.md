# Changelog

Every notable change to this Neovim config, newest first. Built from the
full git history on 2026-10-09, then maintained going forward — see
CLAUDE.md: every commit that changes behavior gets an entry here in the
same commit.

## 2026-12-26

- **Stop loading the debugger at startup, and load the decorating plugins after the first file is drawn**
  - nvim-dap (with dap-ui, nio, virtual text and mason-nvim-dap) no longer
    loads on VeryLazy; it loads on its keys or the first `require("dap")`.
    The freeze just after launch went from a median ~244ms to ~177ms.
  - The debug adapters (java-debug-adapter, java-test, js-debug-adapter) are
    installed by mason-tool-installer now, in the background at startup, which
    is what loading dap early used to buy.
  - `ftplugin/java.lua` registers the java adapter when nvim-dap loads instead
    of loading it: `jdtls.setup_dap` requires dap, so it would have moved the
    cost onto the first Java file. nvim-dap's config fires a synchronous
    `User NvimDapLoaded`; lazy's own `LazyLoad` is scheduled, so the F5 that
    loaded dap would have found no java adapter.
  - New `User FileShown` event, fired a tick after the first file is read.
    nvim-colorizer, barbecue, indent-blankline, vim-illuminate and
    treesitter-context load on it instead of BufRead, so they no longer delay
    the first paint: first-open median ~430ms to ~366ms.
  - nvim-colorizer attaches to the already-open buffers when it loads late.
    Without this, the first file of the session got no colour swatches.

## 2026-12-13

- **Group lua/config/ into core, lsp, java and run**
  - 17 modules in one flat folder are now in four, by what they serve:
    `core/` (options, keymaps, autocmds, autosave, bigfile, alternate),
    `lsp/` (capabilities, file_ops, lsp_reap, format), `java/` (jdk, project,
    java_source, spring_javaformat) and `run/` (runner, tasks, problems).
    `require("config.jdk")` is now `require("config.java.jdk")`, and so on.
  - Only paths changed. The full suite passes and startup is unchanged.

- **Add structural text objects and Java save actions, move mason to its new org, and update every plugin**
  - `nvim-treesitter-textobjects` (loaded by its keys, nothing at startup)
    adds `af`/`if` (function), `ac`/`ic` (class) and `aa`/`ia` (parameter) in
    operator-pending and visual mode, for Java and TypeScript. Neovim 0.12's
    built-in `an`/`in` only grows a selection node by node.
  - jdtls organizes imports on save (`java.saveActions.organizeImports`):
    unused imports go and the rest are sorted, ~45ms per write. Off in a
    spring-javaformat project, whose formatter runs after the write and orders
    imports differently.
  - `williamboman/mason*.nvim` specs now name `mason-org/*`, the repositories
    GitHub redirects them to. The clone directories and lock keys are unchanged.
  - `lazy-lock.json`: every plugin moved to its latest commit, including
    nvim-lsp-file-operations and diffbandit.nvim, which were held back. The
    full suite passes and startup is unchanged (~52ms).
  - The rule for which servers `:JdtlsClean` stops now lives in
    `config.lsp_reap.project_clients`, next to the list of servers it reaps,
    instead of inline in `ftplugin/java.lua`. No behavior change; it has unit
    tests of its own.

## 2026-12-01

- **Remove the Google Java Style profile; format Java with jdtls's built-in default**
  - `java-google-style.xml` is deleted and jdtls is no longer pointed at a
    formatter profile, so Java files format with Eclipse's built-in default
    — tab indentation, 120-column wrap — the same default VS Code's Java
    extension uses. A project that keeps its own Eclipse formatter settings
    (`.settings/org.eclipse.jdt.core.prefs`) now gets them; the profile url
    used to override them for every project.
  - The Google import layout (`importOrder = { "#", "" }`) went with it;
    imports now follow jdtls's default grouping (java, javax, org, com).
  - The Java column marker moves from 100 to 120 to match the new wrap, and
    `:checkhealth nvim-ide` no longer looks for the profile file.
  - spring-javaformat projects are unaffected: they are formatted by
    Spring's own engine, not jdtls.

- **Fix the Gradle version pin, replace the gradlew-based Spring formatter, and correct the 2026-11-15 entries**
  - The Gradle pin from `57369c0` never reached jdtls. `wrapper.enabled` was
    written `x ~= nil and false or nil`, which is `nil` for every `x`, and
    jdtls reads `java.import.gradle.version` only when `wrapper.enabled` is
    `false` — so every Gradle project still ran its own wrapper and trust
    prompt exactly as before. Now a plain `if`, and the empty table it used
    to send (encoded as `"wrapper":[]`) is gone too.
  - The wrapper's version is found upward from the jdtls root, not only at
    it: root detection stops at the nearest `settings.gradle`, which a nested
    or included build has below the directory carrying `gradle/wrapper/`.
    Pre-release versions (`9.0-rc-1`, milestones, snapshots) are read whole,
    and a commented-out older `distributionUrl` is skipped instead of winning.
  - The "no `gradle` on PATH" warning now only fires for a Gradle build. It
    used to fire on every `.java` buffer of a Maven project on a machine with
    no Gradle installed.
  - `:JdtlsClean` now stops the project's spring-boot server when its root is
    an ancestor or descendant of jdtls's, not only when the two are equal.
    boot-ls roots at `.git`/`mvnw`/`gradlew` while jdtls also stops at
    `settings.gradle`, so the two often differ and the JVM survived. jdtls
    itself keeps exact matching, so a nested build's server is left alone.
  - The `spring_javaformat` formatter ran `./gradlew formatMain`, which could
    not work from an editor: it reformatted the whole source set on disk
    rather than the buffer, left a `.conform.*.java` temp copy inside
    `src/main/java`, raised "file changed since reading it" on the next save,
    was unavailable whenever nvim's working directory was not the Gradle root,
    sent `src/integrationTest` to `formatMain`, and could not run for Maven
    projects at all. It now runs Spring's own formatter engine on the buffer
    through stdin/stdout (`lua/config/spring_javaformat.lua`) — ~0.3s per
    save, after the write, honouring the project's `.springjavaformatconfig`.
    The engine jar comes from the local Maven/Gradle cache when it is there,
    else a one-time download from Maven Central, checked against its sha256.
  - Format-on-save no longer falls back to jdtls's Google style for these
    projects. "fallback" runs the LSP whenever no formatter is available,
    which is exactly the first saves while the jar is fetched.
  - Detection now finds the projects it was written for: Spring Boot and
    Spring Framework apply the plugin only in `buildSrc/build.gradle`, with
    the version in `gradle.properties`, so neither was detected. It also
    reads the Maven plugin's version, and treats a `.springjavaformatconfig`
    as enough on its own.
  - `declares_spring_boot` and the javaformat check now share one build-file
    scan instead of two copies of the same loop.
  - Explorer renames sent the LSP refactor request once more for every time
    the explorer had been opened, and applied the server's edit that many
    times over. The pinned nvim-lsp-file-operations (`3d40a10`, since
    `f5d8f48`) subscribes to nvim-tree on every `FileType NvimTree`, so four
    opens meant four `willRenameFiles` requests per rename — and a rename
    before the tree had been drawn sent none. Its folder wiring also failed on
    every folder create/remove ("Handler for event FolderCreated errored").
    `lua/config/file_ops.lua` now makes those subscriptions itself, once.
    This went unnoticed because the installed checkout here was an older
    commit than the pin; every green test run before today ran against it.
  - The 2026-11-15 entries cited three hashes that exist nowhere
    (`e86d95a`, `9528c9f`, `1df444d`); they now cite the real commits. One
    bullet there described a "fixed local Gradle install" this repo never
    had; it is corrected in place.
  - `docs/keymaps.html`: Ctrl+a (Select all) and Ctrl+g (Go to line) were
    missing. Visual `S` was listed as both Flash and nvim-surround; Flash owns
    it at runtime, so the surround entry now says so and points at `gS`.

## 2026-11-15

- **Rewire spring-boot.nvim onto its native-LSP API again, pin jdtls's Gradle import to the project's own wrapper version, and stop leaked spring-boot JVMs on :JdtlsClean** (`57369c0`)
  - spring-boot.nvim (as of upstream `9880be4`) migrated fully onto native
    `vim.lsp.config`/`vim.lsp.enable` and dropped the pre-native
    `launch.update_ls_config`/`start`/`ls_autocmd` API this config's own
    `spring_boot_ls_gated` FileType autocmd used to drive by hand. `setup()`
    now enables the server itself; the java-only Spring Boot gate moves onto a
    `server.root_dir` wrapper, same idiom already used for angularls — safe
    this time because the resolved root reaches `on_dir` as a plain string,
    not through `launch.update_ls_config`'s root-substitution path that broke
    this exact wrapper idiom back on 2026-10-09.
  - jdtls refused Gradle imports that use the project's own
    `gradle-wrapper.jar` ("could be malicious") with no way to answer the
    prompt from Neovim. (This bullet first said the config "forced a fixed
    local Gradle install"; nothing in this repo ever did — before this commit
    `import.gradle` set only `java.home`. Corrected on 2026-12-01.) Now reads the
    version straight out of the project's own `gradle-wrapper.properties`
    (never executes it) and hands Buildship `java.import.gradle.version`, so
    it fetches/uses the exact pinned Gradle through its own Tooling API.
    Falls back to a fixed local install (and the wrapper's trust prompt) only
    when no `gradle-wrapper.properties` exists at all.
    **It did not work as shipped** — see the 2026-12-01 entry: the line that
    was meant to turn the wrapper off could never produce `false`.
  - `:JdtlsClean` only ever force-stopped the `jdtls` client for a project's
    `root_dir`. A long session turned up two live `vscode-spring-boot-tools`
    JVMs for one project after repeated `:JdtlsClean` cycles — its own
    `root_dir()` always resolves the same root, so the duplicate came from
    nvim believing the earlier client was gone (no client left to reuse) while
    its JVM process never actually exited. `:JdtlsClean` now force-stops any
    `spring-boot` client at that root too, same as it already does for jdtls.
  - `tests/integration/project_gating_spec.lua` rewritten against the new
    `vim.lsp.config["spring-boot"].root_dir` seam (previously: the now-gone
    FileType autocmd with `vim.lsp.start` stubbed). Dropped the
    JSON-serialisability regression test this rewrite made moot — the new
    seam never passes anything through `init_options.workspaceFolders` to
    begin with, so that failure mode can't recur the way it did on 2026-10-09.

- **Add diffbandit.nvim merge-conflict resolver, and a Spring javaformat-aware Java formatter** (`6fd1a5e`)
  - diffbandit.nvim fills a real gap in the git stack (gitsigns/diffview/neogit):
    none of them wire up a merge-conflict UI, so there was no `git mergetool`
    equivalent at all. Only its merge resolver and git-scoped diff review get
    keymaps (`<leader>gm`, `<leader>gD`) — everything else overlaps gitsigns/
    diffview/neogit and stays reachable by `:DiffBandit*` command name only. No
    tagged release exists yet (installed off `main`).
  - Most Spring Boot *applications* are fine with jdtls's own Google-style
    formatter on save. The actual Spring Framework/Boot repos (and any project
    that opts into their convention) build with the `io.spring.javaformat`
    Gradle plugin instead, which jdtls cannot run — it's a separate
    shaded-Eclipse engine with Spring-specific AST passes, reachable only
    through its own Gradle task, and formatting to Google style on every save
    in such a project actively disagreed with what `./gradlew check` enforces.
    `lua/config/project.lua`'s new `declares_spring_javaformat` detects it;
    `lua/plugins/editor.lua`'s new `spring_javaformat` conform formatter runs
    `./gradlew formatMain`/`formatTest` for those projects only, everything
    else still falls through to the lsp_format fallback as before.

## 2026-10-28

- **Update 4 pinned plugins: neogit, nvim-lspconfig, nvim-tree.lua, schemastore.nvim** (`435c43e`)
  - `lazy-lock.json` pins bumped to each plugin's current commit. `make lint` and `make test-unit` pass on the updated set.
- **Fix 18 bugs found by a full-codebase code review**
  - Fifteen came out of the review; the last three were found while writing the
    regression tests for the first fifteen, which is the argument for writing
    them. Every one is covered by a spec — `./tests/run.sh all` is 34 spec files
    passed, 0 failed (4 assertions skipped for a missing tool/parser/JDK), and
    `make lint` passes.
  - **Java project roots** (`ftplugin/java.lua`): `find_root` returns the
    *nearest* ancestor holding any marker, and `pom.xml`/`build.gradle` were in
    that set — so in a multi-module build every module became its own project.
    Opening files from three modules started three jdtls JVMs and three
    Gradle/Maven imports, and for Gradle a subproject imported standalone cannot
    resolve `project(':lib')`, i.e. no classpath and zero completions in a
    project that builds fine on the command line. Now two passes: root markers
    (`.git`/`mvnw`/`gradlew`/`settings.gradle[.kts]`) first, module files only if
    those find nothing, then the buffer's own directory — never `getcwd()`, which
    is frequently `$HOME` and makes jdtls index the whole home directory.
  - **jdtls refused to start on small machines** (`ftplugin/java.lua`): mason's
    launcher hardcodes `-Xms1G` before appending our `--jvm-arg`s, so wherever
    the heap sizing lands under 1024MB the JVM got `-Xms1G` with a smaller
    `-Xmx` and died with "Initial heap size set to a larger value than the
    maximum heap size". That is 682MB on a 4GB laptop or inside a 4GB
    devcontainer and 512MB at 2GB — jdtls attached and immediately exited, Java
    completion silently absent. Fixed by passing our own `-Xms` (a quarter of the
    heap, floor 128MB), which lands after the launcher's and wins.
  - **One bad bundle killed debugging entirely** (`ftplugin/java.lua`): the
    java-debug glob used `glob(pat, true)`, whose two-argument form returns a
    newline-*joined string* — so two side-by-side mason versions pushed one
    unreadable `"…plugin-0.53.1.jar\n…plugin-0.54.0.jar"` entry into `bundles`,
    and jdtls's `loadBundles` throws on a bad entry and aborts the whole list.
    `<F5>`, `<leader>dR`, `<F10>`/`<F11>` and the Run toolbar all went dead at
    once, silently. Both the list form and a readability filter over every
    source (including `spring_boot.java_extensions()`, which this config does not
    control) with a WARN naming the dropped jar.
  - **`:JdtlsClean` cleaned the wrong project** (`ftplugin/java.lua`): the
    command was global but `workspace_dir` is a per-project local and this file
    is re-sourced per java buffer, so the surviving closure belonged to whichever
    project was sourced last — with two projects open, `:JdtlsClean` from A
    deleted B's workspace, reported success and fixed nothing. Now buffer-local,
    with the client stop filtered to this `root_dir` (it used to force-stop every
    Java project in the session) and `doautocmd FileType` instead of `:edit`,
    which aborts with E37 on a modified buffer — the common case, since you reach
    for `:JdtlsClean` when completion dies mid-edit, and the workspace was
    already deleted by then.
  - **Saving a build file never reindexed anything** (`lua/config/autocmds.lua`):
    both the new-`.java` and the Gradle-refresh autocmds guarded on a *global*
    `get_clients({ name = "jdtls" })` and then dispatched through
    `vim.lsp.buf.execute_command`, which is `buf_request(0, …)` against the
    *current* buffer's clients — and `build.gradle` is filetype `groovy`, which
    jdtls never attaches to. The guard passed, the "refreshing…" toast appeared,
    the request went nowhere. New `jdtls_for(path)` picks the client whose
    `root_dir` contains the path (longest match, so a nested module beats its
    aggregator) and sends through the client object, which also drops a
    deprecated API. The ancestor test is a component-boundary one, not a string
    prefix: `/p/app` is not an ancestor of `/p/app-legacy/build.gradle`.
  - **Reindexing applied to whatever you had navigated to**
    (`lua/config/autocmds.lua`): the new-`.java` handler resolved its target
    buffer inside a one-second `defer_fn`, long enough to switch files. The
    buffer name is captured up front now.
  - **Auto-save silently stopped saving from the second edit on**
    (`lua/config/autocmds.lua`): the `BufLeave` write fired no
    `BufWritePre`/`BufWritePost` at all, so `auto_save_stamp` never re-stamped
    and the staleness guard then refused every later write, blaming an external
    change that never happened — every edit after the first lost on `:q!` or a
    crash. It also meant `auto_create_dir` never ran (a new file in a
    not-yet-existing directory was discarded) and auto-saved buffers were the
    only ones skipping format-on-save. One word: `nested = true`.
  - **Auto-save's staleness guard failed open three ways**
    (`lua/config/autosave.lua`): it compared `getftime(name) > known`, one-sided
    and at second resolution. `getftime` returns -1 for a missing file, so
    `-1 > known` is false and a path deleted or renamed away got *recreated* from
    the stale buffer — renaming `Old.java` to `New.java` in a terminal split left
    both on disk, two classes of the same name and a build that stops compiling.
    An external write in the same wall-clock second compared equal and was
    clobbered. And mtime moving *backwards* is `<`, not `>`, which `tar -x`,
    `unzip`, `cp -p`, `rsync -a`, `git checkout` and `touch -r` all do routinely.
    Now mtime sec + nsec + size, which is what Neovim's own `buf_write`
    compares, with the stamping (`M.stamp`) moved next to the comparison so the
    stored shape has one owner — plus a `type(known) == "table"` guard, because a
    buffer stamped before a config reload still carries the old bare number and
    indexing it raised *inside* the `BufLeave` callback, aborting the write and
    losing the edit: the exact outcome the guard exists to prevent.
  - **LSP `<C-k>` broke window-up in every file you were editing**
    (`lua/plugins/lsp.lua`, `lua/config/keymaps.lua`): signature help was gated
    onto `<C-k>`, and a buffer-local mapping always beats a global one — so
    `<C-k>` moved up a window in a scratch buffer, a terminal and the file tree
    and did nothing of the sort in a real file, while `<C-h>`/`<C-j>`/`<C-l>`
    kept working. An asymmetry inside one four-key set is the kind of thing you
    blame on the terminal. Moved to `<leader>lk`, where the rest of the
    non-vim-standard LSP verbs already live.
  - **Capability-gated mappings were never taken back**
    (`lua/plugins/lsp.lua`): `gate()`'s removal branch only runs while a client
    is *attaching*, so a buffer that lost its server kept all ~16 of them —
    `gr`, `gi`, `gD`, `<leader>rn`, `<leader>ca`, `<leader>ls/lw/lo/lt/lc/lC`,
    `<S-F12>`, `<C-S-o>`, `<C-t>` and insert `<M-k>`. After `:LspStop`, a crash,
    or `lsp_reap` reclaiming an idle jdtls they answered "no client supports …"
    or opened an empty picker: exactly the "present but dead" state the gate
    exists to prevent. `<C-t>` was the worst — it stayed shadowed, so the
    built-in tag-stack pop its own comment promises as the fallback never came
    back. New `LspDetach` handler over a `gated` list that `gate()` populates
    itself, so it cannot drift from the call sites.
  - **The idle-server reaper leaked the servers it existed to reap**
    (`lua/config/lsp_reap.lua`): `client:stop()` with no argument defaults to
    `exit_timeout = false`, which sends a `shutdown` request and nothing else. A
    jdtls wedged on a Gradle import never answers it, the JVM stays resident with
    its whole heap, and `_is_stopping` makes `is_stopped()` true immediately — so
    the sweep guard then hid it from every later pass, permanently and
    invisibly. Now a 10s timeout: a number rather than `true` because jdtls
    flushes its index and project metadata on shutdown and a corrupted workspace
    is worse than a few seconds of resident JVM.
  - **Angular build errors parsed to an empty quickfix list**
    (`lua/config/problems.lua`): `$VIMRUNTIME/compiler/tsc.vim` only knows tsc's
    parenthesised form, and the two patterns added here captured the code with
    `TS%n` — so Angular's template errors (`NG8001`) and i18n ones were dropped,
    which is most of what an Angular build produces. Rewritten to eight entries
    covering `Error:`/`Warning:`-prefixed webpack output, the bare
    `path:line:col - error …` form, and esbuild's two-line shape (Angular 17+,
    the default builder for every new project since) with the code left in the
    message. Two subtleties are recorded in the file because both are
    load-bearing: the prefixed entries exist because an errorformat entry is not
    anchored to the line start, so `%f` ate the `Error: ` prefix and produced
    unjumpable rows from a parse that looked like it worked; and the one-liners
    must precede the multiline entries, because the trailing `%C%.%#` swallows
    any line while a multiline message is open.
  - **Stop killed an unrelated debug session** (`lua/config/runner.lua`):
    `is_running` asked `dap.session() ~= nil`, i.e. "is *any* debug session live
    anywhere", and nothing ever cleared a dap entry from `jobs`. The two faults
    compounded: run a main class, let it finish, then start any unrelated session
    (a jest test, a Chrome attach, another project's main) and the finished
    target reported itself as running — Run refused with "already running" and
    Stop terminated that other session. Fixed by stamping the registry id into
    the DAP config and matching on identity against `dap.sessions()` (an accurate
    live set, since nvim-dap's own `on_close` removes entries), dropping the dead
    entry when the scan comes up empty, and having `M.stop` make our session
    active before `dap.terminate`, which acts on the active one.
  - **Tasks that start the application had no Stop and no Restart**
    (`lua/config/runner.lua`): the picker lists `bootRun` in every Gradle build
    and `spring-boot:run` in every Maven one, plus the project's npm scripts — so
    the tasks it offers include long-lived processes, and all of them went
    through the build path, which registers nothing. Ending one meant finding its
    terminal and pressing Ctrl-C, and the toolbar's Run afterwards started a
    second copy that died on the port the first still held. A task that starts
    the app now registers under the target's own id, sharing the toolbar's entry.
  - **jdtls startup, autosave, dap and run-state fixes all shipped with
    regression tests** (`tests/`): new cases in `java_ftplugin_spec.lua`,
    `autosave_spec.lua`, `autocmds_spec.lua`, `lsp_reap_spec.lua`,
    `problems_spec.lua`, `runner_spec.lua` (unit and integration),
    `lsp_attach_spec.lua`, `editing_spec.lua`, `plugins_load_spec.lua`,
    `plugin_specs_spec.lua` and `terminal_spec.lua`.
  - Found while writing those tests, not by reading — **the main terminal `cd`'d
    nowhere for any path with a space in it** (`lua/plugins/terminal.lua`):
    toggleterm's `change_dir` is `send(fmt("cd %s", dir))` with no quoting, and
    `dir` comes from `expand("%:p:h")`. The shell answered "cd: too many
    arguments" and stayed put, so every later `git commit` or `mvn test` typed
    there ran against the previous project with nothing on screen to say so — and
    a directory name containing `;` executed whatever followed it. Hand-rolled
    with `shellescape`, reproducing `change_dir`'s early-out so repeated toggles
    in one directory still send nothing (without it every toggle dropped a `cd`
    and a `clear` into the shell, wiping the output of whatever had just run).
  - And — **`<C-\>` opened no terminal at all for the rest of the session once
    you had typed `exit`** (`lua/plugins/terminal.lua`): toggleterm never clears
    `term.job_id`, and `close_on_exit` deletes the buffer and with it the channel,
    so a `job_id ~= nil` test said "running" and the `cd` went into nothing —
    `E900: Invalid channel id`, thrown out of the keymap callback before
    `toggle()` ran. Now a `pcall` with the directory assignment as the recovery,
    so the respawn gets it as its cwd. `config.runner`'s similar-looking
    `term_live` is deliberately *not* reused here and says why in the code: that
    one asks "has the process exited", this one "can I still write to this
    channel", and `jobwait` pumps pending exit callbacks, which inside a keymap
    callback lets an unrelated terminal's close take the keypress down with it
    (observed: `E444`).
  - `lazy-lock.json` is unchanged on purpose — the installed checkouts drifted 27
    plugins ahead of the pins during this work, so the pins stand and the
    checkouts need a `:Lazy restore`.
- **Kill a test run's whole process group on timeout, not just nvim itself** (`211a70f`)
  - `tests/run.sh`'s watchdog only ever sent SIGTERM to the headless `nvim` process it started. An integration spec that starts a real `jdtls`/`spring-boot-tools` JVM as nvim's child was never touched by that signal — nvim exits, the JVM doesn't, and it's now an orphan with no parent to reap it. Confirmed in practice: dozens of abandoned `vscode-spring-boot-tools` JVMs (each `-Xmx1G`) accumulated across a run of interrupted/timed-out test invocations and triggered an OOM kill on the machine.
  - Fixed with `set -m` around the backgrounded `"$@" &` so it gets its own process group (bash gives a job started under job control its own pgid, equal to its pid), then `kill -s TERM -- -"$pid"` on both the timeout path and as an unconditional backstop after every `wait` — the negative pid targets the whole group, so nvim and anything it spawned die together. Verified directly (not just by reasoning about it): a throwaway script reproduced the old leak (a backgrounded child survived its "parent"'s `kill -TERM`) and confirmed the new version kills both.
  - No portability loss: `set -m`/`kill -s TERM -- -$pid` are both plain POSIX-ish bash, unlike `setsid` (not on macOS) or GNU `timeout` (the reason this watchdog exists at all per the comment already here).
- **Turn inlay hints off by default; keep `<leader>uh` as the per-buffer switch** (`211a70f`)
  - Every buffer used to auto-enable inlay hints the first time a client attached. Removed that default-on behaviour: hints now stay off until `<leader>uh` turns them on for that buffer.
  - Not a plain deletion — the single-owner inlay-hint fix (`lsp.lua`, the `hint_rank`/`hint_owner` ownership logic from `8ebe50f`) used the same "already initialised" bookkeeping to recover from a real scenario: an LSP server crashes or `:LspRestart`s (a new `client_id`), nvim's own core LspDetach handler force-disables `is_enabled()` because no provider remains, and the replacement client then attaches to a buffer that still *wants* hints. A first attempt that just dropped the auto-enable broke exactly this recovery (`tests/integration/inlay_hint_spec.lua`'s "releases ownership when the owning client detaches" started timing out). Fixed by splitting the one sentinel into two: `hints_wanted` (sticky per-buffer "the user asked for this," set only by `<leader>uh`, survives a detach) and `hints_initialised` (per-provider-set "already requested," reset on a full detach so the next provider forces a fresh request) — `make lint`, `make test-unit`, and `tests/integration/inlay_hint_spec.lua` (10/10) all pass.
- **Update ~30 pinned plugins via a deliberate `:Lazy update`** (`211a70f`)
  - `lazy-lock.json` bumped intentionally after an earlier `:Lazy install` (installing `image.nvim`/`diagram.nvim` below) accidentally dragged ~20 unrelated plugins to their current HEAD as a side effect, including `telescope.nvim` — which broke the `Ctrl+.` / `<F4>` Telescope code-action picker. First reverted to the prior pins and ran `:Lazy restore` to confirm that fixed it, then did a real, deliberate `:Lazy update` across the board rather than leaving the config on a half-upgraded, half-pinned mix. `make lint` and `make test-unit` pass on the updated set.
- **Add inline Mermaid diagram rendering in markdown buffers** (`211a70f`)
  - `3rd/image.nvim` (rendering backend, `kitty` — Ghostty implements the Kitty graphics protocol, so no Überzug++/sixel fallback is needed here) plus `3rd/diagram.nvim` (extracts ```` ```mermaid ```` fences and shells out to `mmdc` to rasterize them). Both ft-gated to `markdown`, matching render-markdown.nvim's lazy-loading.
  - Requires `mmdc` on PATH (`npm i -g @mermaid-js/mermaid-cli`, installed into the nvm-managed node's global prefix rather than vite-plus's bundled runtime, which hijacks the default npm global prefix via its `env node` shim on PATH) and a Chromium/Chrome binary for mmdc's own headless rendering — found this machine's system `google-chrome` with no extra config; `puppeteer`'s own bundled-Chromium postinstall script was skipped (npm's `allowScripts` guard) and was unnecessary here as a result.
  - `magick_cli` (the default processor) just needs ImageMagick's CLI, already present — no luarocks, no `build` step.
  - `<leader>mv` opens the diagram under the cursor full-size in a new tab (`q`/`Esc` to close); new which-key group `<leader>m` "markdown" in `ui.lua`.
  - `lazy-lock.json` updated via `:Lazy install` for both new plugins; `make test-unit` (19/19 files, including `plugin_specs_spec.lua`'s lock-file checks) and `make lint` both pass. Verified `mmdc` renders a real diagram to PNG outside Neovim and that both plugins `require()` cleanly with the `<leader>mv` keymap registered in a real buffer; the actual on-screen Kitty-protocol rendering still needs a check in a real Ghostty TTY (headless nvim has no terminal to draw into).

## 2026-10-22

- **Align the keymap with VS Code's defaults, without giving up vim's own keys** (`73fa190`)
  - The rule applied: wherever VS Code's chord was held by something this config *invented*, VS Code wins and the old binding moves to a `<leader>` key; wherever it was held by something **vim** owns, vim wins. So `<C-d>`/`<C-u>` (scroll), `<C-w>` and `<C-h/j/k/l>` (windows) are untouched, and VS Code's Ctrl+D "add selection to next match" stays unbound rather than displacing half-page scroll.
  - Moved to make room: buffer list `<C-b>` → `<leader>bb`, recent files `<C-t>` → `<leader>fr`, AI panel `<C-g>` → `<leader>aa`, AI prompt `<C-a>` → `<leader>ap`, close-other-splits `<C-S-o>` → `<leader>so`, paste-without-overwrite `<C-S-p>` → `<leader>p` (visual). All five land in which-key groups that already existed and were registered with no members (`<leader>a`, `<leader>b`, `<leader>f`, `<leader>s`), so nothing new had to be invented to label them.
  - Gained: `<C-b>` sidebar, `<C-f>` find in file, `<C-S-f>` find in files, `<C-S-p>` command palette, `<C-a>` select all, `<C-g>` go to line, `<C-S-m>` problems, `<C-S-k>` delete line, `<C-CR>`/`<C-S-CR>` insert line below/above, `<M-Up>`/`<M-Down>` move line, `<M-S-Up>`/`<M-S-Down>` copy line, `<M-A>` block comment, `<M-F>` format, `<M-O>` organize imports, `<S-F12>` go to references, `<C-S-o>` go to symbol in file, `<C-t>` go to symbol in workspace, `<C-S-h>` replace in files, `<C-S-g>` source control, `<C-S-d>` run and debug, `` <C-`> `` terminal.
  - Fixed a collision that had been live for a while: `<C-S-o>` was bound globally to close-other-splits *and* buffer-locally to organize-imports in `lua/plugins/lsp.lua` and `ftplugin/java.lua`. The buffer-local mapping shadowed the global one, so one chord organised imports in TS/Java and closed splits everywhere else. Organize imports is now `<M-O>` (VS Code's Shift+Alt+O) in both places.
  - Fixed a second, quieter one found by probing rather than by reading: vim-visual-multi's `VM_maps` claimed `<M-Down>`/`<M-Up>` for add-cursor, and it loads at `VeryLazy` — after `keymaps.lua`. Those are VS Code's *move line* keys; VS Code puts add-cursor on Ctrl+Alt+arrow, which is where VM's are now. The new move-line mappings would otherwise have been dead on arrival.
  - `<C-Tab>`/`<C-S-Tab>` for buffer switching were **not** added, and `<C-Home>`/`<C-End>` were not mapped: `ghostty +list-keybinds --default` binds `ctrl+tab`/`ctrl+shift+tab` to tab switching (the only two Ctrl-without-Super defaults it has), and `<C-Home>`/`<C-End>` are already `gg`/`G` built in.
  - `<C-S-o>` and `<C-t>` are capability-gated per buffer, not global. Ctrl+T especially: with no server it falls back to Neovim's own pop-tag-stack, so a global mapping would have taken that away everywhere to add a key that works somewhere. Verified in a real TTY against `ts_ls` — all three new LSP chords buffer-local and described — and against a scratch buffer, where they are correctly absent.
  - Mac Cmd (`<D-...>`) equivalents are not here by design; they live on the `mac-config` branch.

## 2026-10-20

- **Add neogit for staging and committing, on `<leader>gg`** (`6cb080f`)
  - The gap it fills: gitsigns stages the hunk under the cursor in the file you are editing, and diffview reviews a revision range. Neither answers "what is about to go into this commit, and what is not". neogit's status buffer shows untracked, unstaged, staged and recent commits at once, with `s` to stage the thing under the cursor, `u` to unstage, `x` to discard, `c` for the commit menu, `?` for help, and `<Tab>` to unfold a file into its hunks (so `s` on a hunk stages just that hunk).
  - Wired into what already exists rather than bolted alongside it: `diff_viewer = "diffview"` plus `integrations.diffview = true`, so `d` on a file opens the diffview configured in the entry below — hatched fillers, dimmed context, no diagnostics. `integrations.telescope = true` gives the branch and commit pickers the same finder as the rest of the config.
  - Both integrations default to auto-detect, which does work here (neogit's `check_integration` runs `pcall(require, name)` and lazy.nvim hooks `require`, so the pcall loads the lazy plugin). Pinned explicitly anyway, because auto-detect answers "whatever is installed" and not "what this config chose" — installing fzf-lua or snacks for an unrelated reason would silently stop the pickers being telescope, since `finder.lua` checks the integrations in a fixed order.
  - `graph_style = "unicode"` for the commit graph instead of ASCII pipes and slashes, and the fold chevrons are diffview's `` / `` rather than neogit's `>`/`v`, so an expandable row looks the same in both git UIs. `signs.hunk` is deliberately left at its default of two empty strings — diffview has no hunk-level fold to be consistent with, and a chevron on every hunk header is noise.
  - `cmd` + `keys` only, so it costs nothing at startup. Verified in a real TTY against a throwaway repo: neogit still unloaded after boot, `<leader>gg` live, the status buffer rendering all four sections, and — the part that matters — pressing `s` on a modified file moved it from "Unstaged changes (2)" to "Staged changes (1)" with `git diff --cached --name-only` confirming the index really changed.
  - This is the Magit model (keyboard-driven text buffer, one key per action), not the IntelliJ model (checkbox tree and a Commit button). It sits beside diffview rather than replacing it; `<leader>gv` is still the review view.
- **Make side-by-side diffs readable instead of stock** (`5c2cd62`)
  - The complaint was the look of `<leader>gv` (`:DiffviewOpen`), and almost none of it was diffview's fault: diffview was declared with **no `opts` at all**, and `diffopt`/`fillchars` were never set anywhere in this config, so every diff rendered on Neovim's and diffview's untouched defaults.
  - `fillchars` had no `diff` item, so Neovim used its default of `diff:-` — the band of dashes filling the empty side of an unbalanced hunk, which is the loudest thing on screen in a side-by-side diff and sits exactly where a GUI client leaves a quiet shaded gap. Now `diff:╱`. Verified by reading the rendered screen cells in a real TTY: 666 hatch glyphs across 9 rows, **zero dash bands**.
  - `linematch` was on Neovim's default of 40 lines, and linematch is what pairs a changed line with its counterpart so the two sides align and `inline:char` can highlight just the differing words. Past the limit it gives up entirely — which is why the hunk in the screenshot had nothing lined up. Raised to 60; real JS/TS hunks pass 40 routinely. `algorithm:histogram` added too, so a moved block stops being reported as an unrelated add and delete.
  - Set globally rather than in diffview's spec, because three things render diffs here and only one is diffview: `<leader>gd` is gitsigns' diffthis and `:diffsplit` is built in. `vertical` is in the list for the same reason — those two now open left/right like diffview already did.
  - diffview itself: `enhanced_diff_hl` dims unchanged text so the inline character highlight has something to stand out against; `disable_diagnostics` for both the diff and file-history views, since harper_ls grammar-checks comment prose and every other server reports against a revision that is not the file on disk, making every squiggle in a diff a false positive by construction (diffview already did this for the 3-way merge tool only); `folder_statuses = "always"` so the changed-files tree answers "what changed under here" without being collapsed first; and a `diff_buf_read` hook turning `list` off, since whitespace marks earn their place in a buffer being edited and these are not editable.
  - `winbar_info` is deliberately **not** on, though labelling each pane with its revision is the obvious thing to want. barbecue rewrites the winbar of every buftype-`""` window on CursorMoved and can only be excluded by buftype or filetype (`barbecue/ui.lua`: `M.update`), neither of which separates a diff buffer from the file it came from — so excluding diff panes would mean excluding every JavaScript buffer everywhere. Recorded in the spec and in the comment so switching it on has to go past the reason it cannot work.
  - **No plugin was added.** diffview, vgit.nvim, fugit2.nvim, neogit and lazygit were reviewed first. vgit is the closest match in concept (its `project_diff_preview` is a changed-files list plus a side-by-side diff with staging and a commit UI) and was rejected on three verified counts: its open issue #439 says a non-empty `winborder` is unsupported and this config sets `winborder = "rounded"`; issue #430 says it cannot be lazy-loaded, so it would cost startup time for a gutter gitsigns already draws; and its defaults claim `<C-j>`/`<C-k>` plus five of this config's `<leader>g*` keys. fugit2 needs libgit2 as a system library, flags large-repo performance as a known problem, and lists keybinding remapping as unfinished. Worth knowing separately: **diffview's last upstream commit was 2024-06-13**, with 131 open issues including a reported memory leak (#613).
- **Format JS/TS with oxfmt instead of prettier, same style** (`1392832`)
  - The fallback for projects with no prettier config of their own now runs `oxfmt` (the Oxc project's formatter) against a new `.oxfmtrc.json` at the root of this repo. The style is unchanged — the same five commerce-api ESLint rules, now as config keys rather than CLI flags.
  - Measured before swapping, not assumed: 60 real files from the work commerce-api repo (read-only, piped through stdin) came out **byte-identical** from prettier-with-the-house-flags and from oxfmt-with-the-house-config, as did hand-written `.tsx`/`.jsx` cases. Five runs cost prettier 0.33s of CPU and oxfmt 0.03s. Formatting is async (`format_after_save`), so this is machine load rather than keystroke latency.
  - A config file is not a stylistic choice here: oxfmt has **no style CLI options at all**, so the house style has to live on disk. It lives in this repo so it travels with the config rather than needing to be planted in every project. `--disable-nested-config` goes with it, so a stray `.oxfmtrc.json` in a subdirectory cannot merge over the top of the house style on some files and not others.
  - A project that ships its own `.oxfmtrc.json` is routed to the plain built-in formatter, which reads it — the same deference the prettier branch has always had, newly necessary because the fallback now passes an explicit `-c`. A prettier config still wins over an oxfmt config, because prettier is what a project's CI and pre-commit hooks actually run.
  - prettier and prettierd stay installed and in use: JSON/CSS/SCSS/LESS/HTML/YAML/Markdown are not oxfmt filetypes, and any project with its own prettier config must keep being formatted by the tool its CI runs. `:checkhealth nvim-ide` now reports all three binaries plus the presence of `.oxfmtrc.json` — lose that file and oxfmt still runs and still reports success, with double quotes and an 80-column wrap.
  - On Vite+ itself (viteplus.dev): nothing to buy. It is a commercial Vite superset that bundles Oxc; oxfmt and oxlint are free MIT binaries on npm and in mason. **oxlint was declined** — it reads ESLint v8-format `.oxlintrc.json` and cannot read the flat `eslint.config.mjs` that commerce-api's husky `pre-push` enforces, so the editor and the hook would disagree about what passes. Reasoning recorded in SUGGESTIONS.md #14.
  - Verified end-to-end in a real TTY, not just through conform's API: a real `:w` on a `.ts` file in a project with no prettier config landed the house style on disk and left the buffer unmodified.
- **Track lazy-lock.json so two machines run the same plugin versions** (`386d712`)
  - The lock file was in `.gitignore`, so every machine resolved plugin branches to whatever was current the day it last ran `:Lazy update`. That is not theoretical drift: it is why Spring Boot LS broke on the Linux machine and not this one — spring-boot.nvim's API differed between the two checkouts, and the test suite could not reproduce the failure because the Mac had the older plugin. A config that is identical in git but behaves differently per laptop is unreviewable.
  - All 71 plugins verified against `~/.local/share/nvim/lazy/` before committing: every pinned commit matches the installed checkout, nothing installed-but-unpinned, nothing pinned-but-uninstalled.
  - `plugin_specs_spec.lua` now fails if the lock file misses a declared plugin or pins one that is no longer declared (`lazy.nvim` excepted — it bootstraps itself), so it cannot silently go incomplete again.
  - The cost is that `:Lazy update` now shows up as a diff, which is the point: a plugin version change becomes a reviewable commit instead of a silent difference between two laptops.
- **Add TS/JS source actions: organize/add/remove imports and fix-all** (`f468ae2`)
  - Java has had these since the start (`<F9>` and `<C-S-o>` for organize imports, `<leader>jg*` for the rest), but TS/JS had none — a file with a stale import list could only be fixed by hunting the action out of the `<leader>ca` menu. New buffer-local maps: `<leader>li` organize imports (also `<C-S-o>`, the same key the Java ftplugin uses), `<leader>lm` add missing imports, `<leader>lu` remove unused code, `<leader>lF` fix all fixable issues.
  - The load-bearing detail: `vim.lsp.buf.code_action` sends the **cursor** position by default, and tsserver answers these document-wide kinds for whatever range it is given. Verified — with the cursor range, "remove all unused code" came back as a resolve-only stub that applied nothing unless the cursor happened to sit on the unused declaration. These pass an explicit whole-buffer range, whose end column is the *last character's* and not the line length, because `opts.range` is mark-like and inclusive and `make_given_range_params` adds one to it before sending.
  - Not installed through `gate()`: gate keys on method support, and the method here is `textDocument/codeAction`, which every server advertises — so they would appear (and find nothing) in Lua, Java and JSON buffers. The real gate is whether the client advertises a kind at or under `source.organizeImports`, matched hierarchically because tsserver suffixes its own (`source.organizeImports.ts`). That also picks exactly one client per buffer, which matters for fix-all: eslint advertises `source.fixAll.eslint` and nothing that organizes imports, so without that condition both servers would claim `<leader>lF` and whichever attached last would own it.
  - `context.only` matches hierarchically too, so in a buffer with eslint attached `source.fixAll` matches both `source.fixAll.ts` and `source.fixAll.eslint` and `apply = true` stops auto-applying and opens a picker — hence the explicit client filter.
  - Both regressions are negative-checked in `lsp_attach_spec.lua` (24 cases): reverting the gate to method support fails two, dropping the explicit range fails one. `tests/helpers/fake_lsp.lua` carries tsserver's real `codeActionProvider` transcribed from a live `initialize`, plus eslint's. Verified end-to-end in a real TTY: all five maps present with the right descriptions, absent in Lua buffers, and all four actions applying with the cursor parked on the last line — including `<C-S-o>` surviving the terminal.
  - One thing to know: `source.fixAll` does **not** cover unused locals (TS 6133), so in a file whose only problem is an unused variable it correctly applies nothing. `<leader>lu` is the one for that.
- **Give eslint's fix-on-save its own toggle, `<leader>ul`** (`35e4b07`)
  - eslint `--fix` runs on BufWritePre and conform runs on BufWritePost, so prettier goes last and wins every disagreement between them. Where a project's eslint config enforces something no Prettier-compatible formatter will write — commerce-api's `space-before-function-paren: never` wants `async(item, ctx)` — the two rewrite the same character back and forth on every save, and the only escape was giving up format-on-save entirely with `<leader>uf`.
  - `config.format` now carries a second switch, `lint_fix_enabled`, which defaults to following format-on-save. So `<leader>uf` still turns off both (otherwise turning format-on-save off would leave JS/TS files still rewriting themselves on save — the one place the setting would look broken), while `<leader>ul` turns off only the lint autofix and keeps prettier.
  - `toggle_lint_fix` reports the *effective* state: with the lint flag on but format-on-save off, the autofix is still off, and saying "enabled" there would be a lie.
- **Replace three Neovim APIs that are removed in 0.13** (`d348e4c`)
  - `vim.highlight.on_yank` (yank flash), `vim.fn.termopen` (the Claude panel's terminal) and `vim.lsp.stop_client` (`:JdtlsClean`) are all deprecated since 0.11 and scheduled for removal in 0.13. Each still works today and each would have failed on the first nightly after removal, in three unrelated places, with nothing in the suite to say why.
  - Now `vim.hl.on_yank()`, `vim.fn.jobstart(cmd, { term = true, … })` (still inside `nvim_buf_call` — the terminal attaches to whatever buffer is current when the job starts), and `client:stop(true)` per client, since `get_clients` already hands back client objects.
  - The panel specs transcribed `termopen` as the spy target, so they would have gone green against a panel that no longer opened. They now spy `jobstart` and additionally assert `term = true` is passed: drop that one field and `jobstart` still succeeds and the panel still opens — onto an empty scratch buffer, with `claude` running where you cannot see it. `java_ftplugin_spec.lua` spies the client instance's own `:stop` for the same reason.
- **Start the Spring Boot language server again, gated without a root_dir wrapper** (`1d23b18`)
  - `8ebe50f` (2026-10-09) gated boot-ls to real Spring Boot projects by wrapping `server.root_dir` in a function. That broke boot-ls everywhere, including in Spring projects. spring-boot.nvim's `launch.update_ls_config` only substitutes its own root when `root_dir` is falsy, so the wrapper function survived into `client_config.init_options.workspaceFolders = client_config.root_dir` (launch.lua:78) and the `initialize` request died in the JSON encoder: `vim/lsp/rpc.lua:269: Cannot serialise function: type not supported`. Every `.java` and `application.properties` buffer threw that on BufReadPost, boot-ls never attached, and each session leaked one orphaned JVM — the process spawns before `initialize` fails, so nvim never tracks it and never stops it.
  - The plugin's own `M.root_dir` also takes no arguments and *returns* the root instead of calling `on_dir`, so it is not a `vim.lsp.config` root_dir callback at all. There is no correct wrapper to write.
  - Gate it from the outside instead: `autocmd = false` to stop the plugin starting boot-ls on every `.java` file unconditionally, plus our own `spring_boot_ls_gated` FileType autocmd that checks `project.declares_spring_boot` for `java` only (yaml/jproperties still get completion outside a confirmed Spring project, as before). `launch.start`/`update_ls_config` read the *current* buffer rather than one passed in, so the call is wrapped in `nvim_buf_call` — otherwise a Spring file that gets a FileType while unfocused (session restore, `:bufdo`, quickfix population, `config.file_ops`' bufload) starts boot-ls with another buffer's root and file URI.
  - lazy.nvim runs this config function *in response to* the FileType that loaded the plugin, and that event is not replayed for an autocmd registered during it — so the buffer you opened to trigger the load is started explicitly.
  - project_gating_spec.lua's spring-boot tests ran green against the broken config because they stubbed the plugin's launch module, which the real code path no longer goes through. They now drive the real `spring_boot_ls_gated` autocmd with `vim.lsp.start` stubbed, no longer skip (15/15, 0 skipped), and one new case JSON-encodes the resolved client config so a non-serialisable field fails the suite instead of only the editor.

## 2026-10-09

- **Fix the spring-boot.nvim crash and quiet harper_ls** (`8ebe50f`)
  - spring-boot.nvim updated to Neovim's native vim.lsp.config/vim.lsp.enable framework and dropped launch.start/update_ls_config entirely, so every java/yaml/jproperties buffer crashed with "attempt to call field 'update_ls_config' (a nil value)". Rewire java.lua onto the new API, keeping the java-only Spring Boot gate via a root_dir wrapper (same idiom as angularls), and rewrite project_gating_spec.lua's spring-boot tests against the new vim.lsp.config["spring-boot"].root_dir seam.
  - harper_ls was logging "Settings must be an object" on every config push because no settings table was ever given it; an explicit empty one quiets it.
  - This commit's own message additionally (and wrongly) blamed a specific runner_spec.lua test for 40 leaked, never-stopped vscode-spring-boot-tools JVM processes found during this work (12GB+ RAM). That test turned out not to reach the real gate at all — `H.quiet_buffer` suppresses FileType for the whole load, not just the explicit filetype assignment. See the correction below.
- **Add CHANGELOG.md seeded from full git history, correct an earlier diagnosis** (`e9028b9`)
  - A regression assertion added to the above test (`lsp_starts.count > 0`) immediately failed, proving the gate never fires there — the stub and assertions were removed again as factually wrong, not shipped.
  - A direct probe (a real `.java` buffer opened via `tests/full_init.lua`, no test harness involved) confirmed the actual mechanism is real: it spawned a live vscode-spring-boot-tools process in ~200ms. But no spec in the current suite reaches that path unsuppressed — project_gating_spec.lua stubs the launch, java_ftplugin_spec.lua deliberately avoids the Spring fixture. The 40 processes most likely came from real manual TTY verification sessions during this feature's development (this repo's own commit history is full of "verified end-to-end in a real TTY against a real Spring Boot project"), not from `make test`.
  - tests/helpers/init.lua's H.cleanup() now force-stops any untracked real "spring-boot" client at the end of every spec file regardless of which test started it, as defense in depth — nothing in this suite currently relies on one surviving, unlike the jdtls specs it deliberately leaves alone.
  - Added tests/integration/harper_ls_spec.lua: regression coverage for the harper_ls settings fix above, which previously had none.

## 2026-10-08

- **Make the JS/TS fallback style the one the work codebases enforce** (`2d73c17`)
  - The fallback formatter for projects with no prettier config of their own was Google's JS/TS style guide, which was a guess at a house style rather than one anybody here is held to. Replace it with the style commerce-api actually enforces, read off its eslint.config.mjs and confirmed with `eslint --print-config` (128 rules resolved) rather than from the file, and matching the four legacy .eslintrc.yml copies in that repo.
  - prettier_google -> prettier_house, with five flags for the five rules prettier can express: quotes/single, indent/2, max-len/120, comma-dangle/never, arrow-parens/as-needed. semi, object-curly-spacing, jsx-quotes, brace-style and eol-last are already prettier defaults and stay unspelled.
  - The editor half was the necessary other change, not cosmetics. The global settings are 4-wide hard tabs for Java's sake, so JS/TS buffers inherited those while the formatter wrote spaces — which is why the old fallback passed --use-tabs --tab-width=4 to paper over it. js_ts_settings now puts both sides on 2-space soft tabs, with colorcolumn matching --print-width instead of sitting at the global default.
  - One rule has no prettier flag: space-before-function-paren/never wants `async(item, ctx) =>` and prettier always writes `async (item, ctx) =>`. Pinned as a test so it stays a recorded limitation. `eslint --fix` closes it, which is that repo's only enforcement path anyway — it ships no prettier at all, just eslint on pre-push and post-commit.
  - Tests assert on real prettier output for all five flags, not just argv: prettierd would silently swallow every one of them. Verified end to end in a TTY session — indent settings on real .ts/.js/.tsx/.jsx buffers, commerce-api itself resolving to prettier_house, and format-on-save landing the formatted result on disk (format_after_save is async, so an in-buffer check passes before the write does).
- **Add the six SpaceVim-derived features: build problems, Java generate, and four more** (`a7b021c`)
  - Implements SUGGESTIONS.md #8-#13, all Linux/Windows-first and all verified against a real Spring Boot project in a real TTY rather than only under test.
  - #8  lua/config/problems.lua  <M-q>        build output -> quickfix #9  lua/config/java_source.lua <leader>jg* jdtls source.generate.* keys #10 lua/config/alternate.lua  <leader>fa   class <-> test, component <-> template #11 lua/plugins/lsp.lua       <leader>lo   Trouble symbols outline #12 lua/config/tasks.lua      <leader>rt   task picker over the runner's target #13 lua/plugins/editor.lua    <leader>uu   undotree
  - Four findings that the static research did not predict, each recorded where it belongs:
  - Gradle prints every javac diagnostic twice -- once as task output, once indented under "What went wrong" -- and vim's errorformat skips leading whitespace, so both copies matched. One missing semicolon read as "2 problems (2 errors)". problems.parse now dedups on file+line+severity+text.
  - <M-o> was already neotest's. A lazy `keys` stub is created when lazy.setup runs, i.e. after init.lua has sourced config/keymaps.lua, so the collision silently replaced the mapping: the key registered, carried neotest's desc and did the wrong thing. The counterpart jump moved to <leader>fa, and plugin_specs_spec.lua now fails on that whole class of collision.
  - nvim-jdtls registers no handler for java.action.generateAccessorsPrompt, so getters/setters fell back to workspace/executeCommand, which jdtls does not implement for *Prompt commands. java_source.setup registers it, built from the two requests read out of org.eclipse.jdt.ls.core_1.60.0.
  - source.generate.finalModifiers and source.sortMembers return no action in a class with nothing to do, which reads as two dead keys and is not: Eclipse's comparator sorts by category, not alphabetically, so an already-categorised file sorts to null. Neovim itself notifies "No code actions available".
  - No new startup cost: every module is require-driven, undotree is cmd-triggered, startup stays at 29.7-33.4ms against a 28.1-35.1ms baseline with one start plugin. make lint clean; 33 spec files pass, 0 fail.

## 2026-10-07

- **Make explorer renames LSP-aware, and get the edits to disk** (`2b29086`)
  - Renaming a .java file in nvim-tree was a rename on disk and nothing else: the class inside kept its old name and every reference to it kept pointing at a type that no longer existed, with nothing on screen to say so.
  - jdtls does implement workspace/willRenameFiles — but InitHandler advertises it only behind isWorkspaceWillRenameFilesSupported, i.e. only if the client asks, and this config asked for neither. Capabilities were built in two duplicated places and jdtls is the one client that does not go through vim.lsp.config("*"), so lua/config/capabilities.lua now owns that table for both call sites.
  - nvim-lsp-file-operations supplies the nvim-tree -> LSP wiring, but stops one step short: vim.lsp.util.apply_text_edits bufloads each referencing file and edits it in memory, never writing, and the auto-save autocmd only ever writes the current buffer. The imports would have been fixed inside nvim while gradle and :Run compiled the stale files. file_ops snapshots which buffers were already dirty on WillRenameNode and writes only the ones the refactor touched on NodeRenamed — not a :wall, since a rename is no reason to write unrelated work in progress. The write is the existing auto-save path, extracted to lua/config/autosave.lua so there is still one guarded write and one warning rather than two.
  - The plugin's own auto_save option is off deliberately: it replaces vim.lsp.util.apply_workspace_edit globally for the session, so every multi-file code action starts auto-writing, and its write has no equivalent of the vim.b.autosave_mtime staleness check.
  - Measured end-to-end against a real gradle project, which is also how the limits got documented: renaming a file fixes the type and its references, renaming a package directory fixes the package declarations and importers, and moving a single file to another directory fixes nothing — jdtls returns no edit for that shape. checkhealth now reports the negotiated capability per client, since that is the one point where the whole feature degrades to silence.
  - Startup is unchanged at 28ms with two start plugins: the plugin is declared lazy with no config, so the capability require does not drag nvim-tree off its cmd-only trigger.
  - Also fixes a shared-helper bug this work exposed: H.cleanup's client:stop(true) is asynchronous, so fake servers stayed attached for the rest of a spec file and answered requests with URIs from tests that had already finished.
- **Add a format-on-save toggle, on by default** (`d098121`)
  - Format-on-save behaves as it always did; leader+uf now turns it off and on for the session, and reports which way it went. Alt+L still formats on demand and is unaffected either way.
  - leader+uf rather than another Alt chord because plugins/ui.lua already declares a leader+u "ui toggles" which-key group, with leader+uh for inlay hints next to it.
  - The state lives in lua/config/format.lua rather than in a vim.g read at each call site, because three places need to agree on the precedence rule: vim.b.autoformat if set, else vim.g.autoformat, else on. Spelling that out three times is how two of them end up disagreeing about what an unset variable means — and `false` has to be distinguishable from unset, so it tests `~= nil` rather than truthiness. That buys a per-buffer opt-out (a generated or vendored file in a session that formats) for free. toggle() clears the buffer-local override as it writes the global, or pressing the key in a buffer that had opted out would announce "enabled" while that buffer's own `false` still won.
  - Both save-time hooks read it, since both rewrite the buffer on save: conform's format_after_save (lua/plugins/editor.lua) and eslint's LspEslintFixAll (lua/plugins/lsp.lua). Leaving eslint out would mean turning the toggle off still reformatted JS and TS files. Returning nil is conform's own documented skip (`if format_args then`, conform/init.lua), so the autocmd stays registered and a write with formatting off costs one table lookup.
  - Verified in a real TTY against a deliberately ugly .js file, driving the mapping with nvim_feedkeys rather than calling toggle() directly so a missing mapping would fail: pressing it once left a real :write completely unformatted, pressing it again restored prettier's rewrite, and Alt+L formatted with the toggle off. keymaps_spec's exhaustive MAPPINGS list caught the new binding, as designed.
- **Add four candidates found on r/neovim's new-plugins feed (2026-10-07)** (`af0c89e`)
  - nvim-lsp-file-operations, tether.nvim, difftsigns.nvim, blink-cmp-deps. All researched and cross-checked against the current config, none trialed yet. tether.nvim supersedes claudecode.nvim (#2) as the one to evaluate first for the Claude bridge slot if that gets revisited — same IDE protocol, plus an explicit accept/reject diff step neither #2 nor the current claude_cli.lua bridge has.

## 2026-10-01

- **Correct the startup headline, and record two rejected optimisations** (`43928e1`)
  - The 334ms -> 31ms table is `nvim --headless --startuptime`, and headless never fires UIEnter, so it never fires VeryLazy either — which is where 23 of the now-lazy plugins actually load. Quoting 31ms alone measured the part of the work that was moved rather than the part that was removed. Measured in a real TTY (min of 5): first paint 74ms, VeryLazy burst finished ~230ms. So the editor appears in ~31-74ms instead of ~334ms and is fully furnished at ~230ms instead of ~334ms; the win is ~1.5x overall and dramatic only for time-to-first-paint.
  - Also recorded as measured-and-rejected, so they are not re-proposed: caching the on-disk size per buffer (getfsize is 1.9us against 0.026us for a line count — ~6us saved per file open, for a cache that goes stale on the log-tailing case the guard exists for), and `defaults = { lazy = true }` (it makes an untriggered spec silently never load; the plugin_specs_spec test added earlier is the better guard).
- **Prepend mason's bin dir exactly once, on the PATH that decides availability** (`c27f533`)
  - conform decides a formatter exists with a bare vim.fn.executable() against the *process* PATH (conform/init.lua: get_formatter_info) and never reads the formatter's own `env`. So the per-formatter `env = { PATH = mason/bin .. ... }` on prettierd and prettier_google was the wrong lever: it made the spawned process resolve while leaving conform convinced prettier did not exist, and an unavailable formatter is skipped silently — JS/TS/JSON/CSS/YAML/MD quietly not formatting on save. config.options prepends it to the process PATH at startup instead, and both formatters inherit that, so the two copies are gone.
  - The other half is PATH = "skip" in mason.setup(). mason's own prepend is unconditional (mason-core/installer/InstallLocation.lua), so with both in place the same directory landed in PATH a second time on every mason load — harmless to resolution, but PATH grew per load and no longer matched what the config set, and no guard in config.options can prevent it from there. The comment and the test name both claimed the guard covered this; they now say which half does what.
  - Verified in a real TTY: mason/bin appears once and first before mason loads and once after forcing it to load, and conform reports both prettier_google and prettierd available.
- **Make the big-file guard actually turn things off** (`9110e1a`)
  - Four of the opt-outs in the big-file path had never once run, and the two that did were partly undone by the plugin they were meant to stop. All of it was invisible headless and found by opening generated files in a real TTY.
  - Timing. config.autocmds is required from init.lua before lazy.setup, so its FileType callback runs ahead of every other FileType handler in the session — including Neovim's own runtime ftplugins, whose `filetypeplugin` group is created while the runtime is sourced, i.e. after the user config. So an inline detach detaches nothing and the attach happens a moment later. Measured both ways: colorizer stayed attached to a 12000-line CSS file, and a 20002-line .lua file came out of the guard with the treesitter highlighter active and 'syntax' empty — no highlighting of either kind, which is worse than doing nothing. The whole teardown, treesitter included, now runs from vim.schedule.
  - rainbow-delimiters was gated on package.loaded["rainbow-delimiters"], which is never set: the plugin attaches from a FileType autocmd in its own plugin/ dir that requires only `rainbow-delimiters.config` and `.lib`. Measured — the top-level key was nil on a 20k-line Lua file with rainbow-delimiters active and 40,000 extmarks placed. Gated on `.lib` now; the call still goes through the public module.
  - illuminate's large_file_cutoff was paired with large_file_overrides on the belief that the cutoff needs it. config.get() returns the overrides *instead of* the config rather than merged over it, so `{ providers = { "lsp" } }` made big files worse, not better: delay fell from 200ms to the 17ms floor and the denylist was emptied, so a 10k-line buffer got a documentHighlight request every 17ms of cursor movement where it had had none. The cutoff alone is what disables it.
  - Detection is now split in two, because neither event sees both halves. BufReadPre judges the file on disk (the buffer still holds the outgoing contents there, so a 3-line file reloaded after 20k lines were pasted into it was being read as big), and it reassigns rather than merely sets, so a file that has since shrunk recovers. BufReadPost covers the files FileType never fires for — a .dump or a no-extension blob — which is the worst case, not an edge case: a 3MB single-line dump was measured coming out of the guard with synmaxcol still at 3000.
  - And a second, much higher tier for the LSP features that scale with document size rather than with the edit. The client stays attached, deliberately: detaching it was the first implementation and it broke three things. lsp_reap derives idleness from client.attached_buffers, so emptying it got the JVM stopped five minutes later with a "no open buffers" toast about a file still on screen; the LspAttach handler binds gd/gr/K synchronously and barbecue attaches navic, so a detach one tick later left those pointing at a client that was gone; and Client:on_attach queues its capability init after firing LspAttach, so our scheduled detach ran first (FIFO) and leaked the augroup it would have removed. Turning off inlay hints, semantic tokens and reference highlighting instead keeps completion, diagnostics and go-to working — big rather than broken — with one WARN per buffer saying so.
  - Verified in a real TTY on generated files. big.lua (20002 lines): ts_hl false, syntax lua, synmaxcol 200, undofile off, colorizer detached, rainbow disabled, illuminate off. big.css (12000): same. blob.dump (3MB, one line, no filetype): synmaxcol 200. small.lua: untouched — ts_hl true, colorizer attached, synmaxcol 3000. Plus 42/42 runtime checks and the unit specs, which now drain the scheduler before asserting.
- **Close the lazy-load gaps the trigger pass left behind** (`0b132b0`)
  - Every one of these is a capability that the previous commit's `cmd`/`keys`/ `event` triggers did not actually cover, found by driving the real config in a TTY rather than headless (headless never fires UIEnter, so VeryLazy never fires and none of this is visible).
  - nvim-tree: `nvim .` / `nvim src/` is not a command. hijack_directories only exists once setup() has run, so waiting for :NvimTreeToggle meant a directory argument opened netrw (measured: `window fts: netrw`). Load it from `init` when argv is a single directory. Six more of its commands were missing too.
  - telescope: vim.ui.select is a third entry point and nobody's keymap. On `cmd` alone, a code action, jdtls's Generate menu or the debug-config picker taken before any finder had been opened got the stock numbered prompt for the rest of the session. A shim loads telescope on first use and forwards; the identity check keeps a failed load_extension from recursing.
  - telescope's notify extension was registered with pcall, which swallowed the failure when a Telescope invocation beat VeryLazy and left `:Telescope notify` broken for the session. require("notify") first instead.
  - nvim-treesitter: TSInstallSync does not exist on the `main` branch. A cmd name that does not exist is worse than a missing one — lazy's stub loads the plugin, deletes itself, then E492s. Replaced with the five commands the branch defines.
  - Comment.nvim: gco/gcO/gcA are created by setup() and keymaps.lua does not own them. Without a trigger they are not unmapped keys that beep; Neovim 0.12 ships its own `gc` operator, so `gc` + `o` comments a different range than asked for.
  - gitsigns: keymaps.lua types `:Gitsigns blame_line`, so a session that never reads a file had the keymaps and not the command — a guaranteed E492. Its BufReadPre rationale was also wrong (setup() does attach to open buffers); corrected to the real one.
  - mason-lspconfig: automatic_enable is off. mason-tool-installer require()s this module at VeryLazy, which could enable servers while nvim-lspconfig was not yet on the runtimepath — measured `is_enabled ts_ls=true` with `cmd=nil`, and vim.lsp.enable's can_start() then rejects them silently.
  - mason-tool-installer: its run_on_start fires from a VimEnter autocmd in its own plugin/ dir, so loading at VeryLazy registered it for an event that had passed and ensure_installed never ran. Call it by hand and drop the dead augroup.
  - Plus a test that keeps the hole from reopening: every top-level spec must declare event/cmd/keys/ft or an explicit `lazy`. A test rather than `defaults = { lazy = true }`, because that default makes an untriggered spec silently never load, which is worse than loading it eagerly.
  - Verified in a real TTY: 42/42 runtime checks, and a probe confirming the directory argument opens NvimTree, :Gitsigns exists with no file read, gco/gcO/ gcA are mapped, vim.ui.select routes through the shim, mti_start is consumed, and no server is enabled before nvim-lspconfig has set its config.

## 2026-09-30

- **Turn SUGGESTIONS.md into a decision record, and correct the cmp comment** (`fbfe72a`)
  - SUGGESTIONS.md proposed three plugin swaps on unmeasured performance claims. It is now a dated record of what was measured and what was decided, so a later reader does not re-open settled questions:
  - 1. blink.cmp -- deferred. It targets completion-engine time, which measurement puts at 0.8-1.9ms (filter + sort of 1000 items) against jdtls round trips of median 27.6ms on member access and 41.4ms on a bare cursor. ~3% of the latency, for a rewrite of every completion mapping and source. 2. claudecode.nvim -- branch trial only. Three factual corrections to the case made for it are listed inline. 3. snacks.nvim -- declined as a swap; the one real gap it named (no big-file guard beyond treesitter) is closed in-tree by config.bigfile instead of by adopting a 20-module collection to use one of them.
  - The cmp `performance` comment claimed max_view_entries cut per-keystroke work ~8x. It does not: cmp/view.lua sorts the full candidate set through all nine comparators and only then slices to that number, so it caps rendering, not sorting. Replaced with what the measurement actually supports -- the debounce/throttle pair is the half that shortens the keystroke-to-menu gap, since cmp's stock 90ms of deliberate waiting was larger than the round trip it was waiting on.
- **Extend the big-file guard into config.bigfile, with an LSP tier** (`cde24df`)
  - The config had one size guard: an inline treesitter check in autocmds.lua. It turned off TS highlighting on a large file and left everything else -- ufo's fold provider, indent-blankline, colorizer, illuminate's regex scan of the whole buffer on every CursorMoved -- running on it, and the LSP had no bound at all.
  - Two tiers rather than one threshold, because the right answer differs:
  - decoration (10k lines / 512KB): losing treesitter highlight, folds, indent guides and colour swatches on a 600KB file is cosmetic.
  - LSP (40k lines / 4MB): detaching the server from a 10k-line Java class would look exactly like broken autocomplete, so that tier is set four times higher -- 40000 lines is gitsigns' own max_file_length default, i.e. the ecosystem precedent. The detach notifies, so it never looks like a bug.
  - Lines *and* bytes, because minified and generated files have few of the former and lots of the latter. Detection runs twice for the same reason: at BufReadPre the buffer is still empty so only the on-disk size is knowable, and the line count only exists from FileType onward.
  - Each plugin is switched off through its own documented per-buffer API, and illuminate through its native large_file_cutoff -- which needs large_file_overrides set alongside it or illuminate never consults it (illuminate/config.lua). That pair keeps illuminate's LSP provider (the server already has the document indexed) and drops only the two that re-scan locally.
  - bigfile.limit() checks package.loaded instead of pcall(require, ...) on purpose: require() is itself a lazy.nvim load trigger, so asking a plugin to do less would otherwise drag it into the session to do nothing. There is a test for exactly that.
  - The LspAttach detach is scheduled, and that is load-bearing: Client:on_attach fires LspAttach and *then* sets attached_buffers[bufnr] as its last statement (runtime/lua/vim/lsp/client.lua), so a synchronous buf_detach_client is silently undone a moment later -- the server keeps the document and the notification still claims it was detached. Found by probing it, not by reading it: the first version printed the warning while the client was still attached.
  - Verified live on a generated 20k-line JSON file: flagged, synmaxcol 200, treesitter highlighter absent.
- **Put mason's bin dir on PATH from config.options, not mason.setup()** (`677807c`)
  - Fallout from lazy-loading mason in the previous commit: the PATH prepend was a side effect of mason.setup(), so with mason deferred behind `:Mason`, nothing mason installed was findable in a normal session.
  - It showed up as prettier silently not formatting on save. conform decides whether a formatter exists with a bare vim.fn.executable(command) against the *process* PATH (conform/init.lua, get_formatter_info) and ignores the formatter's own config.env.PATH -- so the env.PATH this config already sets on prettierd/prettier_google makes the spawned process resolve, but cannot make conform consider the formatter available. An unavailable formatter is skipped with no error, i.e. JS/TS/JSON/CSS/YAML/MD quietly not formatting.
  - Prepended, matching mason's own default (PATH = "prepend"), so resolution order is exactly what it was before; guarded against double-prepending because mason.setup() still does this when the installer eventually loads, and this PATH is inherited by every job the editor spawns.
  - Caught by the test suite (two new SKIPs: "prettier not installed"), which is why the two specs assert on both halves -- that the dir is there, and that it is there exactly once after three loads.
- **Lazy-load the 27 start plugins: 334ms -> 31ms startup** (`d1cf702`)
  - Every plugin in this config was a start plugin except the ones that already declared keys or cmd, so `nvim` paid for lualine, bufferline, telescope, nvim-tree, mason, treesitter, cmp and the rest before drawing anything.
  - Each spec now declares the trigger that matches when its own user-visible behaviour first has to exist, which is the part worth reviewing per plugin -- the comments in each spec give the reasoning where the choice is not obvious. The pattern:
  - VeryLazy for the always-on UI (lualine, bufferline, nvim-notify, toggleterm, neoscroll, harpoon, which-key, visual-multi, emmet, dotenv, mason-tool-installer)
  - BufReadPre/BufNewFile for anything that attaches per buffer (lspconfig, treesitter, rainbow-delimiters, gitsigns, barbecue, ufo, indent-blankline)
  - cmd for the on-demand UIs (nvim-tree, telescope, trouble, mason)
  - InsertEnter + CmdlineEnter for cmp -- CmdlineEnter too, or ":" and "/" completion would only start working after the first insert
  - BufWritePre + ConformInfo for conform; lazy = true for Comment.nvim, which lua/config/keymaps.lua already loads through require()
  - Measured min-of-9, interleaved against baseline, same machine: empty `nvim` 334ms -> 31ms (10.6x); `nvim Play.java` 541ms -> 318ms (1.7x).
  - Verified at runtime rather than by reading the specs: a headless probe drives the real config through each entry point (VeryLazy, opening a Java file, InsertEnter, each command, the <C-/> keymap, a write) and asserts the plugin arrived *and* did its job -- treesitter highlighting active, gitsigns' ]g bound in the buffer, jdtls answering textDocument/completion with real items, conform's BufWritePost hook installed by the pre half of the first write.
- **Add SUGGESTIONS.md: plugin research findings** (`74a42a6`)
  - Shortlist from scanning the current Neovim ecosystem against what this config already runs and already struggles with: blink.cmp (addresses the completion-performance workaround already in lsp.lua), claudecode.nvim (replaces the disk-write-and-poll Claude bridge that caused the reload- race bugs fixed earlier, including the jdtls folding crash in fc6fe4c), and snacks.nvim (lower-priority consolidation of small utility plugins). Not implemented — a reference for a later decision.
- **Add harper_ls for spell/grammar checking in code and prose** (`7a2370d`)
  - Wired the same way as the other servers: mason-lspconfig ensure_installed, vim.lsp.enable, and a filetypes extension (javascriptreact, the one gap in lspconfig's defaults for this stack). No separate on_attach needed — diagnostics and quick-fix code actions ride the existing wildcard on_attach/gate machinery.
  - harper_ls splits identifiers on case/underscore before checking spelling, so getUserId and get_user_id are both read as "get user id" rather than flagged whole.

## 2026-09-20

- **Indent with 4-wide hard tabs instead of 2 spaces** (`5921fa6`)
  - Tab now inserts a tab character (VS Code style), tabstop/shiftwidth 4, softtabstop -1 so Backspace follows shiftwidth. The formatters would otherwise turn tabs back into spaces on save, so they follow suit: java-google-style.xml uses tabulation.char=tab size 4 (continuation indent 2 -> 1 unit so wraps stay 4 columns deep), and the prettier_google fallback passes --use-tabs --tab-width=4. Projects with their own prettier config are unaffected. YAML stays on 2 spaces since it forbids tab indentation. Specs that pinned 2-space indent are updated.

## 2026-09-07

- **Pin Java folding off the LSP provider** (`fc6fe4c`)
  - 7217125 routed Java folding through treesitter instead of jdtls, for a good reason with no test behind it: jdtls's FoldingRangeHandler hits a long-standing JDT-core Scanner bug (source index -1 out of bounds) on some documents (eclipse.jdt.ls #990, #1419, #1815), and ufo cannot survive it. Its LSP client turns only RequestCancelled/ContentModified/ RequestFailed into the internal UfoFallbackException, so an InternalError — which is what a JDT exception arrives as — is re-raised untouched, and nothing in the fold chain catches it (provider/lsp/nvim.lua, provider/init.lua's needFallback, fold/init.lua). The user gets a "Press ENTER to continue" dump mid-edit and folding never recovers for that buffer.
  - The pin is behavioural and points both ways. Java's chain must not contain "lsp"; typescript/javascript must keep it, since ts_ls and angularls fold correctly and a future blanket "just use treesitter" would quietly downgrade the whole TS/Angular half of this config; and the treesitter provider must actually return folds for a real Java buffer, asserted by which lines fold rather than just how many. A chain pointing at a provider that yields nothing would mean no folding at all, which is not what was traded for.
- **Format Java once per save, not three times** (`48ffd1e`)
  - ftplugin/java.lua registered a BufWritePre hook calling vim.lsp.buf.format on the attaching jdtls client — and conform.nvim (plugins/editor.lua's format_after_save) already formats every written buffer. Java has no entry in formatters_by_ft, so conform's `lsp_format = "fallback"` sends textDocument/formatting to that same client: the identical request the ftplugin hook was making. Measured on a Spring project with the jdtls client's request/request_sync wrapped, one :write of one Java file cost THREE formatting round trips — the slowest request jdtls serves. It is one now.
  - The ftplugin copy is the one to lose, and not only because conform's runs async. vim.lsp.buf.format's synchronous path applies whatever edits come back with no staleness check at all, while conform compares the buffer's changedtick before applying (conform/lsp_format.lua) and drops a result a later edit has already invalidated — the difference between reformatting the buffer and silently reverting a keystroke that landed mid-format. conform then re-writes the buffer itself (vim.cmd.update), so a save still leaves formatted content on disk; verified end to end.
  - Also spells the option `lsp_format = "fallback"` in both places it appears, not the old `lsp_fallback = true`. conform still translates the old key in a "For backwards compatibility" block (conform/init.lua) but no longer documents it, so the release that drops it would silently stop formatting exactly the filetypes that depend on it — Java, XML, Lua — with nothing in the logs to say why.
- **Drop core's gr-prefixed LSP defaults, so `gr` fires instantly** (`bf463c2`)
  - Neovim 0.11 started mapping grn/gra/grr/gri/grt/grx itself, in runtime/lua/vim/_defaults.lua. Every one of them shares a prefix with this config's own `gr` (LSP references, bound per-buffer in plugins/lsp.lua's on_attach), which makes `gr` an *ambiguous* prefix: nvim then has to wait out the full 'timeoutlen' — 300ms here — on every press to learn whether a second key is coming. The most-used LSP jump in the config stalled first, every single time, and it looked like a slow language server rather than a keymap collision.
  - Nothing is lost by deleting them. Each already has an equivalent bound here or in plugins/lsp.lua: grn -> <leader>rn (and <F2>), gra -> <leader>ca (and <F4>/<C-.>), grr -> gr, gri -> gi, grt -> <leader>lt, grx -> <leader>cl (ftplugin/java.lua's own cursor-line code-lens runner; nothing in this config renders lenses through vim.lsp.codelens, so core's grx had nothing to run in the first place).
  - pcall rather than a bare vim.keymap.del: deleting a mapping that was never set raises E31, and these only exist from 0.11 onwards.
  - The second spec case pins the property rather than the six names — that nothing longer than `gr` is left sharing its prefix, whoever adds it.
- **Route Java code folding through treesitter, not jdtls** (`7217125`)
  - nvim-ufo's provider_selector asked jdtls for Java folding ranges. Its FoldingRangeHandler hits a long-standing JDT-core Scanner bug (source index -1 out of bounds on certain documents) — eclipse.jdt.ls #990, #1419, #1815, vscode-java #1644. ufo's lsp provider does not catch a live RPC error from that request (it only falls back to indent when the server lacks the capability at all), so the crash surfaced client-side as an unhandled promise rejection dump ("Press ENTER to continue").
  - Switch java to {"treesitter", "indent"}, same shape already used for lua two lines below it. No new dependency: java is already in nvim-treesitter's ensure_installed list. This avoids the buggy request entirely rather than trying to patch around ufo's missing error handling.

## 2026-09-05

- **Add a persistent Run / Restart / Stop / Debug toolbar** (`b278929`)
  - Replaces the single <F3> "Spring Boot: Run" mapping with lua/config/runner.lua, which detects what the open buffer belongs to and offers the four actions for it on the lualine statusline — always visible, clickable, and with Restart/Stop present only while something is really running (polled from job state, so a build that fails on its own takes them away with no keypress). No new plugin and no extra screen line: the statusline is already global, and each button is its own component because lualine's on_click is per component.
  - Also reachable from <leader>rr/rR/rs/rd/ra, <F3>, and :Run / :RunRestart / :RunStop / :RunDebug / :RunAttach with completion over the targets found here.
  - Detects, from the buffer upward with the nearest project winning in a monorepo: Spring (mvnw spring-boot:run / gradlew bootRun), plain Java (main class through jdtls, which is the only thing that knows the classpath), Angular and node (the project's own start/dev/serve script, or npx ng serve, run with the package manager the lockfile names). Debug is one action: Spring starts with JDWP and is attached to as soon as the port opens; Angular starts the dev server, waits for its port, then attaches Chrome; Attach alone works with no project at all, which is what "remote JVM debug" means in an IDE.
  - What the old mapping got wrong, and what building this surfaced:
  - It chose between mvnw and gradlew with a CWD-relative filereadable(), so nvim opened one level above the project — or anywhere in a multi-module build, where the wrapper is at the repository root — ran the wrong wrapper or refused to run while the project was plainly open. The wrapper is now absolute and quoted, and the command runs in the module directory.
  - It kept no process handle, so there was no Restart and no Stop at all.
  - Detection went blank inside the run's own terminal: Run moves focus there, that buffer HAS a name (term://<cwd>//<pid>:<cmd>), so a name-only "is this a file?" check accepted it and the upward search walked a path that does not exist. Stop answered "No run target here" with the build on screen while the process kept running. Found by running a real gradlew bootRun by hand, after 45 headless assertions passed. buftype == "" is the load-bearing check, with a fallback chain of alternate file -> any window's file buffer -> cwd.
  - The build inherited nvim's JAVA_HOME and died before reading the project: with no JAVA_HOME and a Java 8 on PATH, gradlew bootRun fails with "Gradle requires JVM 17 or later to run" while jdtls indexes the same project on a Java 25 it found for itself, and nothing in that message suggests the editor could have fixed it. config.jdk gains env_major() ("what would a child process actually run on"), and the run terminal is given a JAVA_HOME only when the inherited one cannot work — a deliberate one is left alone.
  - Snappiness: detection is cached per buffer and per directory and invalidated only on a build-file write, DirChanged or buffer deletion; running state is one non-blocking jobwait; highlight lookups are cached and cleared on ColorScheme; no plugin is required at module load. Finished run terminals are reaped with shutdown() rather than left orphaned with their scrollback, and cache entries are dropped on BufWipeout/BufDelete.
  - Tests: 29 unit cases for detection and the toolbar, 22 integration cases running real processes for the lifecycle, plus new config.jdk and config.project cases. Verified live against a copy of a real Spring Boot 4 project (33 checks), against a real JVM on JDWP through real jdtls (15 checks: attach succeeded, initialized and configurationDone, and disconnect left the JVM alive), and against a real dev server for the port wait (9 checks). Every fix was sabotage-checked.
- **Run the language servers on the newest LTS JDK, not the newest JDK** (`55f9d92`)
  - jdtls and boot-ls were handed whichever JDK on the machine had the highest major version. On this machine that meant jdtls ran on Java 26 while 25 was sitting right next to it: a long-lived Eclipse/OSGi JVM on a release that gets six months of updates and is where JEP removals land first (sun.misc.Unsafe's memory-access methods are the live example, warned in 24 and going away — and JDT's dependency chain is exactly the kind of code that uses them).
  - config.jdk.newest is now config.jdk.server_jdk, which picks the newest LTS that meets the caller's floor and falls back to the newest JDK of any kind when no LTS does. The fallback matters as much as the preference: on a machine whose only JDK is 26 it is the difference between a working server and none.
  - This caps only the JVM the *server* runs on. Every JDK found is still registered in java.configuration.runtimes with the newest as default, so a project targeting the newest release still compiles against it — verified on this machine: runtimes JavaSE-26*, JavaSE-25, JavaSE-21, JavaSE-17 with the host on 25.
  - LTS is a rule and not a list — 8, 11, 17, then every fourth release from 21 — so 29 in 2027 does not need a code change.
  - :checkhealth now says why the newest JDK is not the one being used, because otherwise the report reads as a discovery bug: the newer JDK is listed two lines above and the server is not on it.
  - Verified end to end against a real Spring Boot project (a copy — this config auto-saves on BufLeave): jdtls launched with --java-executable=.../25.0.4-tem/bin/java, reported openjdk 25.0.4 LTS, imported the Gradle project and returned 14 completions for SpringApplication. including run(). Sabotage-verified: dropping the LTS preference, the fallback, or the cadence rule each fails the case that pins it.
- **Make the Claude/MCP integration work, and make it feel instant** (`da63dca`)
  - The MCP half was dead on arrival: mcp/nvim_context_server.py was registered nowhere — no .mcp.json, no `claude mcp add` — so get_current_file was never callable, the panel's system prompt told Claude to call a tool that did not exist, and every BufEnter wrote a context file nothing ever read. It is now registered inline via --mcp-config on the panel's own invocation, so pulling this repo is the whole install.
  - The visual commands sent the wrong code, or none at all. The maps are plain Lua callbacks with no :<C-u>, so they run with visual mode still active and the '< / '> marks unwritten: measured, getpos("'<") is {0,0,0,0} inside the callback. The first visual AI command of a session reported "No text selected" and sent nothing; every one after it silently sent the PREVIOUS selection. getregion() reads the live selection and also fixes blockwise <C-v> sending whole lines and byte slicing cutting multibyte characters in half.
  - Snappiness, all measured rather than guessed:
  - Answers streamed instead of buffered. --output-format text held the whole response to the end: nothing but "Asking Claude…" until 11.3s on a real request, against first text at 3.9s growing in ~100-160 char steps now. Rendered append-only behind a 50ms throttle rather than re-sending the whole buffer per chunk.
  - One-shot prompts no longer start the user's MCP servers: 3.15s -> 2.32s per request. The panel deliberately keeps them — that is a conversation.
  - The per-BufEnter context write went from a 653us synchronous io.open to an async vim.uv chain (0.8us to dispatch), is skipped entirely until the panel has been opened, and is skipped again when nothing changed.
  - Also fixed, each reproduced first and pinned by a test that fails when the fix is reverted:
  - The context file was /tmp/nvim-claude-ctx: a fixed name in a world-writable directory, where another account can pre-create the path as a symlink and collect the name of every file you open. Now under $XDG_RUNTIME_DIR (falling back to stdpath("cache")), mode 0600, written to a per-pid temp file and renamed into place so a concurrent read cannot catch it truncated.
  - A missing `claude` binary threw out of the keymap instead of explaining itself: jobstart/termopen throw E475 for a missing executable, so the exit-code branch advising "check that claude is installed" was unreachable.
  - The panel became permanently unclosable if the code window went away (E444 on closing the only window, thrown before state.win was cleared).
  - botright 80vsplit left the code window zero columns wide on an 80-column terminal, hiding the file you wanted to ask about. Now 40% capped at 80.
  - Entering the file tree, a terminal or the panel itself overwrote the context record, because the guard only checked that the buffer had a name.
  - The MCP server answered any tool name at all with the context, answered unknown methods with an empty success (a schema violation for anything whose result has required fields), and returned an empty text block for an empty context file.
  - Tests: mcp_server_spec is new (14 cases, driving the server as a real subprocess so the stdout framing is part of what is checked), claude_cli_spec is 68. Both sabotage-verified — 16 deliberate regressions, each caught by the case that should catch it. Full suite green in both tiers.
- **Stop leaking buffers, namespaces, augroups and JVMs per file opened** (`50591a3`)
  - Everything here is unbounded in the number of files or keypresses in a session, which is what makes it worth fixing however small the per-instance cost: capping each instance is no help when the count is what grows. Written Linux-first — the OOM killer picks the largest RSS, so on Linux this class of leak presents as Java completion dying mid-session with nothing in nvim to explain it, where macOS just swaps and gets slow.
  - Every claim below was measured, not inferred.
  - <F3>/<M-r> built a toggleterm Terminal per keypress with close_on_exit = false, so each finished run orphaned its buffer with the full scrollback AND unreachable from toggleterm's registry (__handle_exit does nothing while toggleterm's own TermClose still drops the entry). Finished runs are now reaped when the next starts, via jobwait; live ones are untouched, so a watch task alongside a build still works. shutdown(), not close(): close() only hides the window, which is what left the buffer behind.
  - The Claude panel's on_exit nil'd its handles and nothing else, so claude exiting left the terminal buffer and its window behind while panel_is_open() began reporting false — the next <C-g> opened a second split with a second terminal on top of the stale one.
  - M.ask relied on nvim_create_buf's scratch flag for cleanup, which gives bufhidden = "hide": one whole response retained per press, forever. And dismissing the float early left `claude -p` running, still appending into a buffer nobody can see; a BufWipeout handler now stops the job.
  - Nothing ever stopped a language server: nvim's Client:_on_detach only clears attached_buffers[bufnr], and the only internal client:stop() calls are vim.lsp.enable(name, false) and VimLeavePre. So visiting N Java projects ended with N jdtls JVMs plus N boot-ls JVMs resident. New config.lsp_reap stops the JVM servers only, after five idle minutes, and says so — a jdtls start is a ~30s import, so eager reclaiming costs more than the RAM it frees. It re-derives idleness from attached_buffers each pass rather than bookkeeping from events, because LspDetach fires behind an nvim_buf_is_valid guard and :bwipeout can skip it entirely. A module rather than an inline block so sweep() can take the clock as an argument.
  - java_codelens_<bufnr>: namespaces are process-global and there is no API to delete one, so that was a permanent entry per Java file opened (500 buffers -> 500 namespaces, surviving buf_delete and collectgarbage). Now one shared name, which is safe because every call was already scoped to bufnr. Same for java_ftplugin_<bufnr> and eslint_fix_<bufnr>: nvim reclaims a wiped buffer's autocmds but not the group holding them, so those leaked an invisible empty group each — invisible because nvim_get_autocmds only returns groups that still have autocmds.
  - Abandoning a new .java file left its entry in the new-file tracking table. With :bd that is a wrong answer, not just dead weight: the same bufnr comes back on re-edit, and if the file exists by then BufNewFile does not re-fire, so an ordinary :w paid a full projectConfiguration.update.
  - jdtls ran on the launcher's default heap; -Xmx is now sized from the machine, honouring get_constrained_memory() so a container's cgroup limit is what counts rather than the host's RAM.
  - New specs: lsp_reap_spec (11), terminal_spec (4), plus cases in claude_cli_spec, autocmds_spec, java_ftplugin_spec and lsp_attach_spec. Each was sabotage-verified — the fix reverted, the new assertions confirmed failing — and one sabotage that did NOT fail corrected a false claim in lsp_reap's own comment about attached_buffers. Both tiers pass: 19/19 spec files.
- **Find JDKs the Linux way, and fail loudly when there is none** (`b4dba1d`)
  - Java completion worked on the machine this config was written on and was silently absent on a second (Linux) one. Two independent causes, both environment differences rather than logic errors — which is why only a second machine surfaced them.
  - config.jdk probed only ~/.sdkman/candidates/java/current, so a machine with 21 installed and 17 *selected* reported no JDK 21 at all. jdtls refuses to launch below 21, so that alone turns Java completion off. Every installed sdkman JDK is now a candidate (current still first, so an explicit `sdk use` still wins the same-major dedupe), plus:
  - ~/.jdks/* — IntelliJ's own downloads, very often the only JDK on a Linux dev box and invisible to every system path we globbed
  - ~/.local/share/mise/installs/java/*, ~/.asdf/installs/java/* — by install dir, because these managers put a wrapper *script* on PATH whose ../.. is not a JDK home
  - $JDK_HOME, which several installers set instead of $JAVA_HOME
  - bare `java` on PATH, via its real home: the catch-all for Nix, a hand-unpacked tarball, or any distro layout not globbed. It is also exactly what the mason jdtls launcher falls back to when handed no --java-executable, so including it stops our answer and the launcher's from disagreeing.
  - That last one makes the second fix safe. ftplugin/java.lua used to warn about a missing JDK 21+ and start jdtls anyway; the launcher then aborted itself ("jdtls requires at least Java 21"), leaving a client that attached and immediately exited. The symptom was completion absent with one scrolled-past startup warning as the only clue. Now that PATH java is a candidate, nil means nothing on the machine can run jdtls, so it is fatal, loud, and carries the per-platform install command.
  - Adds :checkhealth nvim-ide (lua/nvim-ide/health.lua) for this whole class: the JDKs found, the one jdtls will launch on, the mason payloads whose absence removes a feature with no error (Lombok, java-debug-adapter, java-test, vscode-spring-boot-tools), and which LSP file-watching backend this OS gave Neovim. That last one is the sharpest platform difference in the stack and it is Neovim's, not ours: recursive fs_event on macOS and Windows, inotifywait on Linux when present, per-directory fs_event otherwise — and under the fallback jdtls can miss a newly created .java file, so completion in it stays empty.
  - Tests: jdk 27, java_ftplugin 32, health 11 (new). The jdk harness now stubs exepath, because on Linux /usr/bin/java is a symlink into a real JDK and would have injected one into every expectation — the same kind of accident that makes a suite pass on one OS only.
  - make lint clean; both tiers green (17 files, 5 skips / 4 slow).
- **Fix nine issues found reviewing the autocomplete/LSP fixes** (`5b200d9`)
  - A code review of 9795b80 turned up nine defects in that round of fixes. Each is fixed here with a spec that fails without it.
  - lua/plugins/lsp.lua
  - on_attach only ever *added* a capability-gated mapping, so client/unregisterCapability left a dead key behind: pressing it reported "server does not support ...", which is what a *missing* mapping would have said honestly. Both handlers are now wrapped and the twelve gated maps go through one `gate()` that adds or removes. Removal ignores any capability another attached client still answers, so eslint cannot take away what ts_ls installed on the same buffer.
  - The inlay-hint re-enable inferred "hints were never on here" from is_enabled(), which is equally false after a <leader>uh toggle-off — so every later jdtls registration switched them back on. First-enable is now tracked per buffer, a re-request happens only when a provider actually joins, and the sentinel is reset when nvim's own LspDetach disable fires (:LspRestart hands the same server a new client id).
  - A burst of registrations (jdtls sends several; ts_ls and eslint register two at startup) re-ran on_attach once per registration — a full supports_method sweep plus ~14 keymap calls each, per attached buffer. Now coalesced to one re-run per buffer per tick.
  - lua/config/project.lua
  - Symlinks were resolved in $HOME but not in the VCS root or the buffer's own directory, and vim.fs.find compares `stop` by raw string equality — so on macOS (/var -> /private/var), for a project reached through a symlink, or for a buffer in a directory that does not exist yet, the bound matched no parent and the walk ran to `/` again. Every path now goes through one resolve(), which descends to the deepest existing ancestor so a not-yet-created directory still compares.
  - The ceiling could sit above $HOME (a `~/.git` dotfiles repo, or `/` under version control), putting $HOME inside the searched range. It is now clamped, including when the root is an ancestor of $HOME.
  - lua/plugins/editor.lua, lua/plugins/java.lua
  - The prettier check read only the nearest package.json, so a monorepo workspace package got the Google fallback while the repo root's "prettier" key (and CI) said otherwise. It now reads every package.json up to the bound, and package.json / the build files double as fallback root markers for projects with no VCS root.
  - lua/config/keymaps.lua
  - <F1> and <C-S-l> duplicated their open-a-log logic; shared as one open_log() that opens in a new tab, readonly and nomodifiable, so auto-save cannot write a stray keystroke back over a file a server is still appending to.
  - tests: project 19, keymaps 23, lsp_attach 17, inlay_hint 10, conform 19. make lint clean; both tiers green (16 files, 5 skips / 4 slow). tests/README.md records the five nvim behaviours these turned up.
- **Fix the four config bugs the test suite pinned** (`9795b80`)
  - on_attach gated its LSP keymaps on client.server_capabilities, which only ever holds the initialize response. jdtls advertises almost nothing there and registers rename, code action and most of the rest once the project is imported, so <leader>rn, <leader>ca and gr were never created in a Java buffer at all. Verified against real jdtls on a Spring project: renameProvider and codeActionProvider are both nil at initialize. Gate on client:supports_method(method, bufnr) and re-run on_attach from the existing client/registerCapability wrapper — keymap.set overwrites, so it is idempotent. That wrapper's inlay-hint re-request folds into the same call, guarded so an unrelated registration does not re-request every hint and a re-run does not undo a <leader>uh toggle-off.
  - <F1> was mapped to :LspLog, which does not exist on Neovim 0.12: nvim-lspconfig's plugin/lspconfig.lua returns early when :lsp already exists, so it registers no Lsp* command at all, and 0.12's own :lsp takes only enable|disable|restart|stop. Open vim.lsp.log.get_filename() directly.
  - auto_create_dir fed URL-style buffer names straight to mkdir. fnamemodify(":p:h") leaves a scheme alone, so writing an oil:// buffer created a cwd-relative junk tree inside whatever project was open. Return early on any non-empty buftype.
  - has_prettier_config and is_spring_boot_project searched upward with no stop bound, so a single ~/.prettierrc or ~/pom.xml changed behaviour for every project on the machine. Both now go through config.project.find_upward, bounded at the VCS root's parent. Bounding there rather than at the nearest build file also fixes multi-module Maven builds, where the POM declaring spring-boot sits above the module.
  - Plus the nine keymaps that had no desc (split resize, centred scroll/search, <Esc>), which which-key showed unlabelled.
  - n <C-w> shadowing the native window-command prefix is left as-is: it is the deliberate VS Code-style binding.
  - Tests: every spec that pinned one of these flips to assert the fix, and tests/unit/project_spec.lua covers the new search bound directly. 16 files, 346 assertions, green on both the normal and NVIM_IDE_TEST_SLOW tiers.
- **Drop Gradle/Buildship artifacts from the test fixtures** (`d9b465b`)
  - .gradle/, .project and .settings/ were left in java-plain and spring-gradle by earlier debugging sessions that ran real jdtls and Gradle against those trees, and went in with the suite.
  - Not just noise: jdtls treats a tree with a .project as an already-imported Eclipse project, so a spec's behaviour could depend on whatever state one of those sessions happened to leave behind. Fixtures are inputs only.
  - The suite passes without them and a full run does not recreate them, so nothing was relying on them. .gitignore keeps it that way.
- **Add unit and integration test suite** (`fc5b2d6`)
  - 15 spec files, 328 assertions, ~20s for the whole run. plenary.busted inside real headless nvim processes, one process per spec file so a spec that installs autocmds or starts an LSP client cannot decide a later file's outcome.
  - make test / test-unit / test-integration / test-slow / lint tests/run.sh [unit|integration|all] [pattern]
  - Two tiers. Unit specs run under tests/minimal_init.lua, which deliberately does not source init.lua — a passing unit spec cannot be passing because some plugin happened to be loaded. Integration specs boot the real config, so lazy.nvim's merge and ordering rules and every plugin's config function are part of what is under test.
  - Language servers are faked in-process (tests/helpers/fake_lsp.lua): vim.lsp accepts a function as `cmd` and uses it as the transport, which gives a real vim.lsp.Client with real capability resolution, real LspAttach and real dynamic registration, with no binary and no project. That is what makes the capability-gated behaviour (which keymaps appear, which client may supply inlay hints) testable at all — the real servers take tens of seconds and decide those things for themselves.
  - Covered: options, keymaps (cross-checked against the source text in both directions so the expectation table cannot rot), autocmds including every auto-save guard, claude_cli, the JDK search, the plugin spec tables, that all 71 plugins load, LSP on_attach, nvim-cmp, conform's formatter selection, angularls and spring-boot project gating, the jdtls config assembled by ftplugin/java.lua, treesitter, and the inlay-hint ownership rule as a regression suite for the redraw crash.
  - The suite pins several known config bugs as current behaviour rather than quietly fixing them, each commented so that fixing one surfaces as a failing expectation. tests/README.md lists them, along with the traps that cost the most time here — maparg falling back to global mappings, --noplugin silently making lazy.setup() a no-op, dynamic capability registration not re-running on_attach, and nvim's own ftplugins starting treesitter regardless of the size guard.
- **Fix autocomplete correctness and latency across all configured languages** (`a4c8049`)
  - Autocomplete was broken or laggy in several distinct ways. Each fix is commented in place with the symptom it produces; the headlines:
  - Inlay hints crashed on every redraw. nvim 0.12 stores hints per client but tracks staleness with a single per-buffer version stamp, so any second provider's response — including an empty one — re-validates the first provider's stale columns and the decoration provider then raises "inlay_hint.lua:362: Invalid 'col': out of range" continuously. Hints are now single-owner per buffer, with a rank so jdtls/ts_ls can take over from a server that answered first with nothing, and released on LspDetach/BufWipeout.
  - JDK discovery. jdtls and the Spring Boot LS only honoured $JAVA_HOME or bare `java` on PATH, so a Homebrew keg-only JDK was never found and Java completion silently did not work. lua/config/jdk.lua globs the real install locations on macOS, Linux and Windows, and both servers now pin an explicit JDK (21+ for jdtls, 17+ for boot-ls) instead of inheriting whatever `java` resolves to.
  - Auto-save and auto-reload fought the completion engine. Auto-save on InsertLeave wrote on every exit from insert mode, which triggered conform's async format-after-save and rewrote the buffer ~130ms later — after typing had resumed. Auto-reload on CursorHoldI reloaded buffers from disk while in insert mode, destroying the completion context. Both events are removed, the mode guard is widened, and auto-save now skips (with a warning) rather than stalling on the invisible "changed on disk" prompt.
  - Treesitter highlighting is now size-guarded: an incremental reparse is paid on every keystroke before cmp debounces, so a 20k-line file read as the completion menu lagging.
  - Visual-mode mappings were bound with "v", which also covers SELECT mode — where LuaSnip puts the cursor on a snippet placeholder and any printable key should replace the selection. Typing J, K or a digit over a placeholder ran these commands instead. All are "x" now.
  - Also: winborder set once instead of per-call-site (cmp's bordered() returns "none" without it), vim.diagnostic.jump instead of the deprecated goto_next/ goto_prev, and vim.g.navic_silence to quiet the cosmetic barbecue/navic warning that had previously been "fixed" by disabling ts_ls in Angular projects.

## 2026-08-09

- **Add inline git blame that appears after the cursor rests on a line** (`0ab0aeb`)
  - gitsigns.nvim already had this built in (current_line_blame), just unused. Shows "<author>, <relative time>" as virtual text after a 500ms delay on the current line — matches the GitLens-style inline blame shown as a reference (VS Code). Only ever activates on git-tracked buffers, same as the rest of gitsigns. leader+gb (blame_line) stays as the on-demand full popup for the complete commit message.
  - Verified the rendered extmark text directly against this repo: "You, 2 months ago", not just assumed the config took effect.
- **Auto-reveal current file in the file explorer on every buffer switch** (`0b8c91e`)
  - nvim-tree's update_focused_file was off — Ctrl+Shift+e already did a manual reveal, but switching files otherwise left the tree wherever it was. Enabled it so every buffer switch auto-expands and focuses the current file's path in the tree, without force-collapsing other folders you have open. Verified end-to-end: opening a file in a subdirectory correctly expands into it and focuses the tree cursor on that file.

## 2026-08-08

- **Ctrl+\ terminal opens/cd's to the current file's directory** (`6abae6c`)
  - Previously used toggleterm's default open_mapping, which just opens in whatever directory Neovim itself was launched from and never changes. Replaced with a dedicated Terminal instance + custom toggle:
  - First open: sets .dir before spawning, so termopen()'s initial cwd is correct (verified via the real process's /proc/<pid>/cwd, not assumed).
  - Already-running shell: calls the built-in Terminal:change_dir(), which sends an actual `cd` to the live shell — process stays alive (history, env, running jobs preserved), just navigates. Also verified via /proc/<pid>/cwd that the shell's real cwd actually changes when switching files and re-toggling.
  - Guarded on buftype ~= "terminal" so pressing Ctrl+\ from inside the terminal itself (to close it) doesn't try to cd based on the terminal buffer's own non-path "filename".

## 2026-08-07

- **Only start Spring Boot LS on actual Spring Boot projects** (`21e8071`)
  - spring-boot.nvim's own autocmd starts boot-ls on *every* .java file unconditionally — it only filename-gates .yaml/.jproperties (checking they're actually application.yml/application.properties), nothing gated .java on whether the project has Spring Boot as a dependency at all. That meant boot-ls was attaching (and wasting resources) on plain Java/Gradle projects like JavaAlgo.
  - Disabled the plugin's own autocmd (autocmd=false) and replaced it with a gated version: for .java files specifically, checks whether any build.gradle/build.gradle.kts/pom.xml from the buffer's directory up to the project root actually mentions org.springframework.boot before starting boot-ls. yaml/jproperties keep the plugin's own existing checks unchanged (delegated to launch.update_ls_config/start as before).
  - Hit two more real bugs while getting this working, not just assumed it worked on the first pass:
  - The FileType event that lazy-loads this plugin fires *before* an autocmd registered inside its own config() can see it, so the very buffer that triggered the load was silently skipped — fixed by also calling the same start logic directly on the current buffer, not just relying on the autocmd for future ones.
  - setup()'s return value has no cmd/root_dir; those only get computed by launch.update_ls_config(), which the plugin's original autocmd always called before start() and which I'd skipped — silently passing cmd=nil to vim.lsp.start(), a no-op with no error.
  - Verified end-to-end against two real projects: a plain Gradle project (JavaAlgo) shows only jdtls attached; an actual Spring Boot project (spring-boot-3-jwt-security) shows both spring-boot and jdtls attached.
- **Fix telescope-ui-select crash on Ctrl+./F4 code actions** (`f9f734c`)
  - The global layout_config = { preview_width = 0.55 } added in the last commit was flat/top-level, which the "horizontal" strategy (find_files, live_grep, etc.) accepts fine but "center" (what get_dropdown() — and therefore telescope-ui-select — forces) strictly rejects with "Unsupported layout_config key for the center strategy: preview_width", crashing every vim.ui.select call including code actions.
  - Nested preview_width under horizontal specifically instead, matching Telescope's own per-strategy config convention, so it only applies to the strategy that actually supports it. Verified by directly invoking vim.ui.select() (no error, was reliably crashing before) and confirming find_files still resolves its preview_width correctly.
- **Replace plain-list code action picker with a navigable Telescope window** (`3e1dc2d`)
  - vim.lsp.buf.code_action() (Ctrl+./F4) was falling back to Neovim's default vim.ui.select UI — a flat numbered list at the bottom you type a number into, not something you can navigate. Added telescope-ui-select.nvim, which redirects vim.ui.select() through a real floating Telescope dropdown instead — same fix applies to jdtls's other vim.ui.select-based menus (Generate Constructors, Override/Implement Methods, this repo's own run-without-debug/code-lens pickers in ftplugin/java.lua). Verified vim.ui.select's resolved source is actually telescope-ui-select's implementation, not the stock default.
- **Apply Google JS/TS style guide as the no-config Prettier fallback** (`a192f4e`)
  - Fetched both style guides directly (jsguide.html, tsguide.html) rather than relying on memory. Confirmed: Prettier's stock defaults already match nearly everything both guides state explicitly (2-space indent, 80-col wrap for JS, semicolons, trailing commas, K&R braces). The one real, confirmed mismatch is quote style — both guides explicitly mandate single quotes; Prettier defaults to double.
  - Projects with their own prettier config are untouched — still exactly respected as before (verified: a project's double-quote/4-space config still produces double-quote/4-space output, unchanged).
  - Projects with no prettier config now fall back to a new prettier_google formatter (plain prettier + --single-quote) instead of skipping Prettier entirely. prettierd can't take this override — it doesn't accept ad-hoc CLI args — so mason-tool-installer now also installs plain prettier alongside it.
  - Note: naming/language-feature rules (no var, interfaces over type aliases, etc.) are ESLint's domain, not Prettier's, and need Google's own eslint-config-google/gts installed per-project — there's no editor-global equivalent the way jdtls's formatter profile works for Java, since the eslint language server needs a real project config to have any rules to check against.
  - Hit and fixed two real bugs while verifying this, not just assumed it worked: prepend_args is silently inert on a new (non-built-in-override) formatter name — conform only reads it via its override-merge path — so args had to be wrapped directly instead; and plain prettier wasn't actually installed anywhere on this machine (only prettierd was, via Mason), which the first end-to-end test caught immediately.
- **Implement Google Java Style Guide formatting** (`7ef915c`)
  - jdtls's format.settings had no url set, so it was silently using Eclipse's own default formatter profile — not Google style, despite a stale comment claiming otherwise (different import layout, no enforced 100-col wrap).
  - Added java-google-style.xml: Google's own official Eclipse formatter profile (google/styleguide, gh-pages branch), wired via format.settings.url + profile = "GoogleStyle".
  - importOrder simplified to a single ungrouped block — Google style (§3.3.3) sorts all imports as one ASCII-sorted block, not grouped by package prefix with blank-line separators.
  - Java indent changed 4->2 spaces (§4.2) and colorcolumn=100 added (§4.4), so what you type before format-on-save already matches the formatter's actual output instead of visually fighting it.
  - Verified end-to-end against a real jdtls session: format-on-save produces correct 2-space/K&R-brace output, and Organize Imports (F9) now sorts ArrayList before List per ASCII order instead of leaving file order.
- **Add Ctrl+. as a code-action alias for VS Code muscle memory** (`39b4386`)
  - F4/leader+ca already trigger code actions; extracted the shared guard logic (warns if no LSP is attached instead of erroring) into a local function and bound Ctrl+. to it too, since that's the familiar Quick Fix shortcut from VS Code and other editors.
- **Remap live grep off Ctrl+Shift+F — terminals claim it as their own find** (`3044bf5`)
  - User hit this directly: pressing the old Ctrl+Shift+F binding opened the terminal emulator's own "Find in terminal" overlay instead of Telescope, since the terminal intercepts that combo before Neovim ever sees the keypress. Moved to leader+/ — Space has no modifier key for a terminal to claim, so it's structurally immune to this class of collision. Updated the keymap reference doc/Artifact to match.
- **Resync keymap reference doc; use vim.uv instead of deprecated vim.loop** (`996ebb3`)
  - docs/keymaps.html was last regenerated before ~10 commits worth of keymap changes. Added: call hierarchy (leader+lc/lC), global symbol search (leader+ls/lw), conditional breakpoint (Shift+F9) and run-last (Ctrl+F5), diffview (leader+gv/gh), session management (leader+uqs/ql/qd), Flash/illuminate navigation, normal-mode line move (Alt+j/k), and the Ctrl+w behavior change (bufdelete.nvim). 138 shortcuts across 16 categories now, up from the original page. Republished to the same Artifact URL so "load up keymaps" still resolves correctly.
  - init.lua: vim.loop is the long-deprecated alias for vim.uv.

## 2026-08-06

- **Guard AI panel against empty selections and silent failures** (`e55af8f`)
  - Explain/Refactor/Fix/Generate Tests/Generate Docs/Ask About now warn and bail if there's no real visual selection, instead of sending an empty-code prompt.
  - M.ask's floating window now surfaces a clear error if the claude CLI exits non-zero with no output (e.g. not authenticated), instead of hanging on "Asking Claude…" forever. Had to check for actual content via table.concat + match, not just #output == 0 — jobstart's on_stdout fires once with data={""} on stream close even when there's no real output, which defeated a naive empty-table check.
- **Add call hierarchy, conditional Prettier, fix angularls attaching everywhere** (`5607411`)
  - Call hierarchy (<leader>lc incoming / <leader>lC outgoing), via Neovim's built-in vim.lsp.buf.*_calls — capability-gated in the shared on_attach, and mirrored into jdtls's separate on_attach since it doesn't go through the shared lspconfig path.
  - conform.nvim: javascript/typescript formatters now skip Prettier entirely in projects with no .prettierrc*/prettier.config.*/"prettier" key in package.json, falling back to LSP formatting instead. Running Prettier unconditionally applies its own defaults (e.g. double quotes), which can fight a project's ESLint style rules and undo its fix-on-save right after it runs. Scoped to JS/TS only — CSS/JSON/YAML/Markdown keep unconditional Prettier since nothing there governs their style.
  - lsp.lua: angularls's own root_markers (angular.json/nx.json) only governed the *cmd* it built, not whether it attached at all — it fell back to cwd as a "single file" root and attached to every TypeScript file, Angular project or not, duplicating ts_ls's diagnostics and causing the same navic "already attached" conflict as the ts_ls exclusion above exists to prevent, just backwards. Mirrored that exclusion onto angularls so it only starts when angular.json/nx.json is actually present.
- **Wire up unused LSP capabilities, fix treesitter/navic bugs, smarter buffer close** (`82f9720`)
  - lsp.lua: document/workspace symbol search and inlay-hint toggle now apply to every LSP server (previously Java-only); TS/JS inlay hint settings were configured but never actually enabled.
  - editor.lua: scss/less now get prettierd formatting on save (Angular component stylesheets were silently unformatted).
  - debug.lua: conditional breakpoint (Shift+F9) and run-last (Ctrl+F5), both plain nvim-dap API calls that had no keymap.
  - java.lua: stop the Spring Boot LS from claiming documentSymbolProvider, fixing a recurring "nvim-navic: Failed to attach to spring-boot ... Already attached to jdtls" warning from barbecue's winbar breadcrumbs.
  - treesitter.lua: this config runs nvim-treesitter's main branch, whose setup() dropped `ensure_installed`/`auto_install` (only `install_dir` remains) — those options were silently no-ops. Replaced with an explicit install() call plus a FileType autocmd to restore auto-install behavior. Also dropped `jsonc`, which isn't a real parser (core already maps it onto `json`) and was failing to install silently.
  - options.lua: relativenumber off, per feedback.
  - ui.lua/keymaps.lua: added bufdelete.nvim and wired it into bufferline's close_command and <C-w> — plain :bdelete doesn't pick a sibling buffer before closing, which was letting other splits expand into the gap instead of showing the next open tab.

## 2026-08-05

- **Add fidget, treesitter-context, diffview; fix LazyGit float crash** (`2784c92`)
  - fidget.nvim: visible LSP progress messages (e.g. jdtls workspace build %)
  - nvim-treesitter-context: sticky function/class signature while scrolling
  - diffview.nvim: full diff view (<leader>gv) and file history (<leader>gh)
  - terminal.lua: LazyGit float_opts width/height were fractional numbers passed straight to nvim_open_win, which requires integers ("Invalid 'width': Number is not integral"). Resolve them via functions instead.

## 2026-07-28

- **Restyle matching bracket highlight, drop active-scope indent guide** (`9f05512`)
  - MatchParen: replace default underline with an ayu-mirage selection-bg box highlight, so cursor-on-bracket pairs stand out like VS Code's bracket-pair highlight.
  - ibl scope (brace-to-brace indent line) tried and disabled per feedback.

## 2026-07-25

- **Add flash, illuminate, colorizer, persistence; normal-mode line move** (`109f411`)
  - flash.nvim: fast jump-to-any-location motions (s/S/r/R)
  - vim-illuminate: highlight refs to symbol under cursor, ]]/[[ to jump
  - nvim-colorizer.lua: inline hex/rgb swatches for css/scss/html/ts/js/lua
  - persistence.nvim: per-project session save/restore under <leader>uq
  - keymaps: Alt+j/Alt+k move current line in normal mode (no selection needed)

## 2026-07-18

- **Revert updateBuildConfiguration to automatic** (`6b257d5`)
  - "interactive" (from the CPU-tuning commit) traded a rare, cheap cost for real friction: new dependencies (e.g. adding Lombok to a project) silently stopped resolving until a reimport was manually triggered via :JdtUpdateConfig, with no obvious signal why. The reimport only runs when a build file is actually saved, so "automatic" isn't a continuous cost — just a per-save one, which is when you actually want it to happen anyway.

## 2026-07-16

- **Merge pull request #2 from lwemzy/java-angular-spring-tooling** (`f53fcd5`)
  - Java angular spring tooling
- **Reduce jdtls background CPU: interactive build config, drop CursorHold refresh** (`b5ddedc`)
  - updateBuildConfiguration: "automatic" -> "interactive". Automatic mode silently reimports the whole Gradle project model in the background on every build-file-adjacent change; interactive prompts instead.
  - Code lens no longer refreshes on CursorHold. It was firing every ~4s (default updatetime) of no cursor movement, making jdtls redo a references+implementations search across the whole visible file while idly reading code. Still refreshes on BufEnter/InsertLeave/BufWritePost.
  - Prompted by a separate system-resource-usage session flagging sustained ~40% CPU from the jdtls process; these are two verified, recurring, avoidable costs in this config, though not confirmed as the sole cause.
- **Fix Java run/debug reliability issues and add keymap reference doc** (`ef68c36`)
  - ftplugin/java.lua: bump jdtls heap 2G -> 4G (OOM was corrupting the JDT search index, breaking vscode.java.resolveMainClass and causing "No configuration found for `java`" on <F5>). Switch the debug console to internalConsole so output routes through dapui instead of a separate run_in_terminal split, which was getting evicted by dapui's own layout reorganization on session start and silently orphaning a terminal buffer per run. <leader>dR now also opens dapui explicitly, since noDebug launches don't reliably fire the event_initialized listener that normally does this.
  - lua/plugins/debug.lua: dapui no longer auto-closes on session terminate/exit for noDebug sessions specifically — a quick console app can finish in under a second, so the old unconditional auto-close was tearing the panel down before its output was ever visible.
  - lua/plugins/java.lua: fix spring-boot.nvim's root_dir being computed once as a static string at plugin-config time (possibly before any .java buffer existed), which could resolve to an empty string and bake a malformed "file://" URI into the server config, crashing it on every document event for the rest of the session. Let it use its own per-call root_dir fallback instead.
  - docs/keymaps.html: searchable reference of every keymap in this config, synced with the version published as a Claude Artifact.

## 2026-07-12

- **Merge pull request #1 from lwemzy/java-angular-spring-tooling** (`c17847b`)
  - Add Spring Boot/Angular support, run-without-debug, and fix code lens…

## 2026-07-11

- **Add Spring Boot/Angular support, run-without-debug, and fix code lens rendering** (`296feb3`)
  - ftplugin/java.lua: extendedClientCapabilities, <leader>dR run-without-debug (jdtls main-class discovery with noDebug), <leader>dB conditional breakpoints, <leader>dr REPL toggle, document/workspace symbol keymaps, format-on-save, and a custom inline code lens renderer that shows references/implementations counts only on the cursor's line (bypasses vim.lsp.codelens's default virt_lines-above rendering, and resolves unresolved lenses via codeLens/resolve). JdtlsClean now waits for a real LspDetach event instead of a fixed 3s timer. Wires spring-boot.nvim's jdtls extension jars into the existing bundle builder.
  - lua/plugins/java.lua: add JavaHello/spring-boot.nvim for Spring Boot Language Server <-> jdtls classpath sync.
  - lua/plugins/lsp.lua: add angularls and vscode-spring-boot-tools; scope ts_ls off in projects with angular.json so angularls is the sole TS server there (fixes duplicate diagnostics and an nvim-navic attach error).
  - lua/plugins/debug.lua: add a pwa-chrome dap config for debugging `ng serve` in Chrome, reusing the existing js-debug-adapter server.
  - lua/plugins/treesitter.lua: add the angular parser.
  - lua/plugins/theme.lua: rainbow-delimiters colors now sourced from ayu-mirage's own syntax palette instead of arbitrary hex values (fixes a harsh red and makes brackets read as part of the theme). The real prior bug was that Treesitter parsers were never actually installed on disk, which silently broke rainbow-delimiters entirely regardless of colors.

## 2026-07-02

- **Add rainbow delimiters, fix jdtls errors, load DAP adapters at startup** (`2f3ad67`)
  - Add HiPhish/rainbow-delimiters.nvim with ayu-mirage colour overrides
  - Register _java.reloadBundles.command handler so jdtls doesn't error on workspace/executeClientCommand calls when debug bundles are present
  - Add Java debug keymaps (<leader>db/dt/du) since F9/F10/F11 are taken by Java-specific tools in the ftplugin
  - Load nvim-dap on VeryLazy so mason-nvim-dap installs java-debug-adapter and java-test at startup rather than waiting for a debug keypress

## 2026-06-21

- **Re-add reload timer; skip during terminal streaming to fix cursor** (`212a8d4`)
  - Timer runs every 2s but skips checktime when mode is 't' (terminal insert) so it doesn't interrupt Claude while streaming output. Fires normally when the user has switched to a code buffer or is in terminal normal mode.
- **Fix cursor breaking in Claude panel; improve file reload trigger** (`40bb422`)
  - Remove periodic checktime timer (was disrupting terminal cursor rendering). Add TermLeave to auto_reload autocmd so checktime fires precisely when switching away from the Claude terminal — no more cursor corruption.
- **Auto-reload buffers while Claude panel is open** (`7333135`)
  - Poll checktime every 2s when the panel is open so any file Claude edits on disk is reflected immediately in the open Neovim buffers without the user having to manually switch windows or trigger a reload.
- **Add silent MCP-based file context for Claude panel** (`c840cb8`)
  - Add nvim_context_server.py: minimal MCP server exposing get_current_file tool
  - Register server in ~/.claude.json as nvim-context MCP server
  - On every BufEnter, write current file/language/line to /tmp/nvim-claude-ctx
  - Claude panel starts with --append-system-prompt to auto-call the tool
  - File switches update context silently with zero UI noise
  - Keep file_prefix() for floating window commands (explain/refactor/fix etc.)
- **Fix deprecation warnings and save errors** (`e160b70`)
  - Replace vim.loop with vim.uv in auto_create_dir (removed in nvim 0.11)
  - Replace vim.lsp.set_log_level with vim.lsp.log.set_level (nvim 0.11)
  - Replace vim.lsp.with handlers with vim.lsp.config wildcard handlers
  - Wrap EslintFixAll in pcall to suppress errors when no eslint config present
  - Switch conform format_on_save async to format_after_save
  - Add autoread + checktime autocmd for external file change detection
  - Add lspkind codicons preset for completion menu icons

## 2026-06-15

- **Fix jdtls stability, log errors, and completion icons** (`bec39b6`)
  - Move jdtls.setup_dap() before start_or_attach to fix _java.reloadBundles.command error
  - Pre-create workspace dir to fix LaunchingPlugin.writeInstallInfo crash
  - Enable autobuild for MapStruct/Lombok annotation processing
  - Add Gradle auto-refresh and new Java file reindex autocmds
  - Fix capability checks in on_attach to prevent MethodNotFound errors
  - Exclude jdtls from mason-lspconfig automatic_enable to prevent duplicate instances
  - Add Spring Boot YAML schema mapping
  - Add log keymaps (F1, C-S-n, C-S-l)
  - Switch completion icons from Material icons to lspkind (VS Code codicons)
  - Increase prettierd format timeout to 5s
  - Fix neoscroll C-b conflict with Telescope buffers
  - Add render-markdown.nvim for in-editor markdown preview

## 2026-06-01

- **Initial Neovim full-stack IDE configuration** (`cfb402a`)
  - TypeScript + Java/Spring Boot IDE with LSP, DAP, treesitter, completion, formatting (conform + prettierd), testing (neotest), git UI (lazygit + gitsigns), Claude CLI integration, Ayu Mirage theme, and FiraCode Nerd Font.

