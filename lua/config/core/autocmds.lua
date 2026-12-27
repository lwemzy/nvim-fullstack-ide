local augroup = vim.api.nvim_create_augroup
local autocmd = vim.api.nvim_create_autocmd

-- Highlight yanked text briefly
autocmd("TextYankPost", {
  group = augroup("highlight_yank", { clear = true }),
  -- vim.hl, not vim.highlight: the old name is deprecated since 0.11 and slated
  -- for removal in 0.13.
  callback = function() vim.hl.on_yank() end,
})

-- Restore cursor position on file open
autocmd("BufReadPost", {
  group = augroup("restore_cursor", { clear = true }),
  callback = function()
    local mark = vim.api.nvim_buf_get_mark(0, '"')
    if mark[1] > 1 and mark[1] <= vim.api.nvim_buf_line_count(0) then
      vim.api.nvim_win_set_cursor(0, mark)
    end
  end,
})

-- Java: 4-wide hard tabs — matches the formatter jdtls uses (Eclipse's
-- built-in default: tabulation.char = tab, size 4; ftplugin/java.lua), so what
-- you type before format-on-save already looks like the result. A project that
-- formats with palantir-java-format (config.java.project) gets 4 soft spaces
-- instead, because that is what Palantir writes.
autocmd("FileType", {
  group = augroup("java_settings", { clear = true }),
  pattern = "java",
  callback = function(args)
    vim.opt_local.tabstop = 4
    vim.opt_local.shiftwidth = 4
    vim.opt_local.expandtab = require("config.java.project").palantir_java_format(args.buf)
    -- Eclipse's default formatter wraps code at 120 columns
    vim.opt_local.colorcolumn = "120"
  end,
})

-- YAML forbids tab indentation, so it stays on 2 spaces despite the global tabs.
autocmd("FileType", {
  group = augroup("yaml_spaces", { clear = true }),
  pattern = { "yaml", "yml" },
  callback = function()
    vim.opt_local.expandtab = true
    vim.opt_local.tabstop = 2
    vim.opt_local.shiftwidth = 2
  end,
})

-- JS/TS: 2-space soft tabs and a 120-column guide, matching what this IDE
-- formats them to (oxfmt_house in lua/plugins/editor.lua, and Prettier's own
-- defaults in any project that brings its own config — both formatters write
-- spaces unless a project asks for tabs). Without this they inherit the global 4-wide
-- hard tabs from lua/config/core/options.lua, so every line typed by hand got
-- re-indented the moment format-on-save ran, and the colorcolumn sat at the
-- wrong width. Separate from yaml_spaces above rather than folded into it: the
-- two share an indent width by coincidence, and only this one has a wrap column.
autocmd("FileType", {
  group = augroup("js_ts_settings", { clear = true }),
  pattern = { "javascript", "javascriptreact", "typescript", "typescriptreact" },
  callback = function()
    vim.opt_local.expandtab = true
    vim.opt_local.tabstop = 2
    vim.opt_local.shiftwidth = 2
    -- 120, the max-len the work configs set. Prettier's stock default is 80, so
    -- a project with its own config may well wrap narrower than this guide.
    vim.opt_local.colorcolumn = "120"
  end,
})

-- Close certain filetypes with just 'q'
autocmd("FileType", {
  group = augroup("close_with_q", { clear = true }),
  pattern = { "help", "lspinfo", "man", "qf", "checkhealth" },
  callback = function(ev)
    vim.bo[ev.buf].buflisted = false
    vim.keymap.set("n", "q", "<cmd>close<CR>", { buffer = ev.buf, silent = true })
  end,
})

local bigfile = require("config.core.bigfile")

-- Flag oversized buffers. Two events, because neither alone can see both halves
-- of the test: at BufReadPre the incoming file is not in the buffer yet, so only
-- its on-disk size is knowable — and that is the half that has to be known early,
-- since LSP attach and the plugins' own BufReadPre/BufReadPost hooks all run
-- before FileType. The line count only exists once the file is in the buffer,
-- which is the FileType handler's turn below.
--
-- Flagged once and remembered in b:bigfile rather than recomputed per consumer,
-- so one file cannot be big for treesitter and small for the LSP.
--
-- Assigned, never merely set: on a reload (this config's own auto_reload group
-- runs `checktime`, and :e! does the same) BufReadPre fires again on the same
-- bufnr, and a file that has since shrunk — a rebuilt bundle, a truncated log —
-- would otherwise stay degraded for the rest of its life. Judged on the on-disk
-- size alone here, because the buffer at this point still holds the *outgoing*
-- contents: a 3-line file reloaded after 20k lines were pasted into it would
-- otherwise be read as big.
autocmd("BufReadPre", {
  group = augroup("bigfile_detect", { clear = true }),
  callback = function(args)
    if vim.bo[args.buf].buftype ~= "" then return end
    local path = vim.api.nvim_buf_get_name(args.buf)
    vim.b[args.buf].bigfile = bigfile.file_over(path, bigfile.MAX_BYTES) or nil
    vim.b[args.buf].bigfile_limited = nil
  end,
})

-- Apply the limits, and start treesitter on everything else.
--
-- Load-bearing: nvim-treesitter `main` no longer starts highlighting itself.
-- Guarded on buftype as well as size: a terminal or prompt buffer has a filetype
-- but nothing to parse.
local function guard(buf)
  if vim.bo[buf].buftype ~= "" then return end
  if not vim.b[buf].bigfile and bigfile.is_big(buf) then
    vim.b[buf].bigfile = true
  end
  if vim.b[buf].bigfile then
    -- Idempotent on its own, but the flag keeps a BufReadPost+FileType pair from
    -- scheduling the plugin teardown twice for one open.
    if not vim.b[buf].bigfile_limited then
      vim.b[buf].bigfile_limited = true
      bigfile.limit(buf)
    end
    return
  end
  pcall(vim.treesitter.start, buf)
end

autocmd("FileType", {
  group = augroup("treesitter_highlight", { clear = true }),
  callback = function(args) guard(args.buf) end,
})

-- BufReadPost as well, for the files FileType never fires for: an extension
-- Neovim has no mapping for (.dump, .bin, a no-extension blob) gets no filetype
-- and therefore no FileType event, so the flag BufReadPre set would be the end of
-- it. That is the worst case rather than an edge case — a 3MB single-line dump is
-- exactly the shape synmaxcol exists to bound, and it was measured coming out of
-- the guard with synmaxcol still at 3000.
autocmd("BufReadPost", {
  group = augroup("bigfile_limit", { clear = true }),
  callback = function(args)
    if vim.bo[args.buf].filetype == "" then guard(args.buf) end
  end,
})

-- Keep the whole-document LSP features off files nobody edits by hand, while
-- leaving the client attached — see bigfile.limit_lsp for why detaching the
-- client, which is what this did first, breaks three other things.
--
-- On LspAttach rather than at start-up time because the servers here are started
-- from several places (vim.lsp.enable from lua/plugins/lsp.lua, ftplugin/java.lua's
-- own start_or_attach) and LspAttach is the one point every one of them passes
-- through, so this cannot be bypassed by adding a server later.
--
-- Notified, unlike every other limit in this file, because it is the only one that
-- takes away something the user asks for by name. Once per buffer: `nvim.lsp.enable`
-- registers a FileType-pattern-* autocmd, so every reload re-attaches every enabled
-- server, and with nvim-notify live an unguarded notify stacks toasts for as long as
-- the file keeps changing on disk.
autocmd("LspAttach", {
  group = augroup("bigfile_lsp", { clear = true }),
  callback = function(args)
    if vim.bo[args.buf].buftype ~= "" then return end
    if not bigfile.is_heavy_for_lsp(args.buf) then return end
    local client = vim.lsp.get_client_by_id(args.data.client_id)
    if not client then return end

    bigfile.limit_lsp(args.buf, client)

    if not vim.b[args.buf].bigfile_lsp_warned then
      vim.b[args.buf].bigfile_lsp_warned = true
      vim.notify(
        ("File is over %d lines / %dMB: inlay hints, semantic tokens and reference highlighting are off here. Completion and diagnostics still work.")
          :format(bigfile.LSP_MAX_LINES, bigfile.LSP_MAX_BYTES / 1024 / 1024),
        vim.log.levels.WARN
      )
    end
  end,
})

-- Track the on-disk identity we last synced with, so auto-save can tell whether
-- the file changed underneath us. The stamping and the comparison live together
-- in lua/config/core/autosave.lua so the shape of the stored value has one owner.
autocmd({ "BufReadPost", "BufWritePost" }, {
  group = augroup("auto_save_stamp", { clear = true }),
  callback = function(ev) require("config.core.autosave").stamp(ev.buf) end,
})

-- Save when focus is lost or when switching away from a buffer.
--
-- InsertLeave was deliberately REMOVED from this list. It made every single
-- exit from insert mode write the file, which then fired conform.nvim's
-- format_after_save (BufWritePost) — an async prettier run that rewrote the
-- buffer ~130ms later, i.e. after you had already started typing again, moving
-- the cursor mid-expression. It also meant two writes per InsertLeave and made
-- format-on-save nondeterministic (conform drops its result with
-- CONCURRENT_MODIFICATION, silently, if you type during the run).
--
-- The write itself, including the "changed on disk" guard, lives in
-- lua/config/core/autosave.lua. It is shared rather than inline because an LSP-aware
-- rename (lua/config/lsp/file_ops.lua) has to write the same way, for buffers that
-- are not the current one.
--
-- nested = true is load-bearing, not hygiene. Without it this :write fires NO
-- BufWritePre/BufWritePost at all, which breaks three things at once and all of
-- them silently:
--
--   * auto_save_stamp above never re-stamps, so from the SECOND edit onward the
--     staleness guard in autosave.lua sees a file whose mtime has moved (we
--     moved it) and refuses to write, blaming an external change that never
--     happened. Every later edit is then lost on :q! or a crash.
--   * auto_create_dir (BufWritePre, below) never runs, so a new file in a
--     not-yet-existing directory is discarded.
--   * conform's format_after_save (BufWritePost) never runs, so auto-saved
--     buffers are the only ones that skip format-on-save.
autocmd({ "FocusLost", "BufLeave" }, {
  group = augroup("auto_save", { clear = true }),
  nested = true,
  callback = function()
    require("config.core.autosave").write(vim.api.nvim_get_current_buf())
  end,
})

-- The jdtls client whose project contains `path`, or nil.
--
-- Scoped by path and NOT by buffer, which is the whole point: both callers
-- below run on a BufWritePost for a file jdtls is not attached to. A
-- build.gradle buffer is filetype `groovy` (build.gradle.kts is `kotlin`,
-- gradle.properties is `jproperties`) and jdtls only attaches to `java`, so
-- java_source.lua's buffer-scoped jdtls_client() cannot be reused here.
--
-- That mismatch was a live bug: these two autocmds guarded on a GLOBAL
-- get_clients({ name = "jdtls" }) and then dispatched through
-- vim.lsp.buf.execute_command, which is buf_request(0, …) against the CURRENT
-- buffer's clients. The guard passed, the "refreshing…" toast appeared, and the
-- request was never sent to anybody — so saving a build file has never actually
-- reindexed anything. Sending through the client object fixes the routing and
-- drops a deprecated API (execute_command is slated for removal in 0.12) at the
-- same time.
--
-- root_dir rather than "the first jdtls": one Neovim session routinely holds
-- several, one per multi-module project, and reindexing the wrong project is
-- both useless and a multi-second Gradle round trip.
local function jdtls_for(path)
  local best
  for _, c in ipairs(vim.lsp.get_clients({ name = "jdtls" })) do
    local root = c.config and c.config.root_dir
    -- Component boundary, not a bare string prefix. `path:sub(1, #root) == root`
    -- says /p/app is an ancestor of /p/app-legacy/build.gradle, so saving a
    -- build file in a sibling directory that merely *starts* with another
    -- project's name reindexed that other project — a multi-second Gradle round
    -- trip, a "refreshing…" toast, and no effect on the file just saved. Same
    -- idiom as lua/config/java/project.lua:98 (written inline there too: that is the
    -- only other place in the config that needs it, and requiring config.java.project
    -- from autocmds.lua for one comparison would pull it into startup).
    if root and (path == root or vim.startswith(path, root == "/" and "/" or root .. "/")) then
      -- Longest match wins, so a nested module beats its aggregator.
      if not best or #root > #(best.config.root_dir) then best = c end
    end
  end
  return best
end

-- Java: reindex project when a new .java file is first saved
local new_java_bufs = {}
local new_java_group = augroup("java_new_file_track", { clear = true })
autocmd("BufNewFile", {
  group = new_java_group,
  pattern = "*.java",
  callback = function(ev)
    new_java_bufs[ev.buf] = true
  end,
})
-- Abandoning a new .java file never reaches the BufWritePost below, so the entry
-- stayed set for the rest of the session. `:bd` is the case that turns that into a
-- wrong answer rather than just a stale byte: unlike `:bw` it keeps the buffer in
-- the list, so re-editing that path later gets the SAME bufnr back — and once the
-- file exists on disk (git pull, a generator, the other end of a rename) the
-- re-edit takes the BufReadPost path, so BufNewFile does not re-fire to justify
-- the mark. The next :w then ran a full java.projectConfiguration.update, a
-- multi-second Gradle round trip plus a "reindexing project…" notification, on an
-- ordinary save. BufWipeout is the milder half: no wrong reindex is possible
-- there, since nvim never hands out a wiped buffer's number again, but the entry
-- is dead weight for the session either way. Same shape as the inlay-hint
-- per-buffer state in lua/plugins/lsp.lua, and cleared the same way.
autocmd({ "BufWipeout", "BufDelete" }, {
  group = new_java_group,
  pattern = "*.java",
  callback = function(ev)
    new_java_bufs[ev.buf] = nil
  end,
})
autocmd("BufWritePost", {
  group = augroup("java_new_file_reindex", { clear = true }),
  pattern = "*.java",
  callback = function(ev)
    if not new_java_bufs[ev.buf] then return end
    new_java_bufs[ev.buf] = nil
    local bufname = vim.api.nvim_buf_get_name(ev.buf)
    local buf = ev.buf
    vim.defer_fn(function()
      -- bufname is captured, not re-read from the current buffer: the one-second
      -- delay is long enough to switch files, and the old code resolved the
      -- target buffer at fire time, so reindexing silently applied to whatever
      -- you had navigated to (or to nothing at all).
      local client = jdtls_for(bufname)
      if not client then return end
      client:exec_cmd({
        command = "java.projectConfiguration.update",
        arguments = { vim.uri_from_fname(bufname) },
      }, { bufnr = vim.api.nvim_buf_is_valid(buf) and buf or nil })
      vim.notify("Java: reindexing project for new file…", vim.log.levels.INFO)
    end, 1000)
  end,
})

-- Gradle: refresh jdtls project config when build files are saved
autocmd("BufWritePost", {
  group = augroup("gradle_refresh", { clear = true }),
  pattern = { "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts", "gradle.properties" },
  callback = function(ev)
    local name = vim.api.nvim_buf_get_name(ev.buf)
    local client = jdtls_for(name)
    if not client then return end
    client:exec_cmd({
      command = "java.projectConfiguration.update",
      arguments = { vim.uri_from_fname(name) },
    }, { bufnr = ev.buf })
    vim.notify("Gradle: refreshing project dependencies…", vim.log.levels.INFO)
  end,
})

-- Auto-reload files changed outside Neovim
-- TermLeave fires when exiting a terminal (e.g. Claude panel) — ideal for
-- picking up file changes Claude made while you were in the terminal.
--
-- CursorHoldI was REMOVED. It ran :checktime from the insert-mode idle timer, so
-- if a file changed on disk while you paused typing (Claude writing files, git
-- pull, tsc/jest --watch) nvim reloaded the buffer *while you were still in
-- insert mode*: your uncommitted text vanished, the completion context was
-- destroyed, and the cursor was relocated into foreign text, so the next
-- keystrokes edited the wrong place. The mode guard below is defence in depth
-- for the remaining events (BufEnter can fire in insert mode).
autocmd({ "FocusGained", "BufEnter", "CursorHold", "TermLeave" }, {
  group = augroup("auto_reload", { clear = true }),
  callback = function()
    -- skip insert, replace, cmdline, terminal and operator-pending
    if vim.fn.mode():find("^[icRrt!]") then return end
    vim.cmd("silent! checktime")
  end,
})

-- Auto-create parent directories when saving a new file
autocmd("BufWritePre", {
  group = augroup("auto_create_dir", { clear = true }),
  callback = function(ev)
    -- Only real files. A plugin buffer (oil://, fugitive://, term://) is written
    -- through a BufWriteCmd and its name is a URL, not a path: fs_realpath
    -- returns nil, fnamemodify(":p:h") leaves the scheme alone, and mkdir then
    -- creates a *cwd-relative* junk tree — writing an oil:// buffer left
    -- ./oil:/tmp/... inside whatever project you were editing. Every such buffer
    -- has a non-empty buftype ("acwrite"/"nofile"/"terminal"); a real file's is "".
    if vim.bo[ev.buf].buftype ~= "" then return end
    local file = vim.uv.fs_realpath(ev.match) or ev.match
    vim.fn.mkdir(vim.fn.fnamemodify(file, ":p:h"), "p")
  end,
})

-- User FileShown: the first file of the session is on screen.
--
-- Fired once, a tick after the first BufReadPost/BufNewFile, so the plugins that
-- only decorate a buffer (colour swatches, indent guides, reference highlights,
-- the sticky context header, breadcrumbs) load after the text is drawn instead
-- of in front of it. Loaded together on BufRead they were a measured ~70-120ms
-- of the first-file freeze; each alone was inside the noise. Every file after
-- the first finds them loaded already, so this is a once-per-session event.
-- Plugins on it must attach to a buffer that is already open: each one's spec
-- says how it does.
autocmd({ "BufReadPost", "BufNewFile" }, {
  group = augroup("file_shown", { clear = true }),
  once = true,
  callback = function()
    vim.schedule(function()
      vim.api.nvim_exec_autocmds("User", { pattern = "FileShown", modeline = false })
    end)
  end,
})
