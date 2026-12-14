-- lua/nvim-ide/health.lua — :checkhealth nvim-ide.
--
-- A health check that is wrong is worse than none: it is read exactly once, by
-- someone whose editor is already broken, and every line of it is a claim about
-- their machine. So the subject here is the *verdict* — which findings come back
-- as error rather than warn, and whether each one fires for the right reason.
--
-- vim.health's five reporters are stubbed rather than driven through a real
-- :checkhealth run, because the report buffer's rendering is Neovim's business
-- and this module's only output is the sequence of calls it makes.

local H = require("helpers")

--- Stub vim.health and return the report as a list of
--- { kind = "start"|"ok"|"warn"|"error"|"info", msg = string, advice = table? }.
---
--- The module resolves each name off the vim.health table at call time, which is
--- what makes this possible; hoisting them into locals at require time would put
--- the report out of reach.
local function report_of(fn)
  local report = {}
  for _, kind in ipairs({ "start", "ok", "warn", "error", "info" }) do
    H.stub(vim.health, kind, function(msg, advice)
      table.insert(report, { kind = kind, msg = msg, advice = advice })
    end)
  end
  fn()
  return report
end

--- Every entry of `kind` whose message contains `needle`.
local function matching(report, kind, needle)
  return vim.tbl_filter(function(entry)
    return entry.kind == kind and type(entry.msg) == "string" and entry.msg:find(needle, 1, true) ~= nil
  end, report)
end

local function has(report, kind, needle)
  return #matching(report, kind, needle) > 0
end

--- Replace config.java.jdk wholesale. Stubbing the module's functions is not enough:
--- it caches its scan in a module-local, so a real list() during a spec would
--- report whatever JDKs the machine running the suite happens to have — and the
--- interesting cases are the ones no developer machine is in.
local function fake_jdk(list)
  package.loaded["config.java.jdk"] = nil
  local jdk = require("config.java.jdk")
  -- Only list() is replaced. Every other function in that module reads its
  -- candidates through M.list() rather than through a captured local, so the real
  -- LTS preference and the real runtime naming are what this report is built
  -- from — a hand-written stand-in for those would have this spec asserting
  -- against a copy of the logic instead of the logic. The require cache is
  -- dropped first so the table being mutated is this case's own.
  jdk.list = function() return list end
end

local function check()
  package.loaded["nvim-ide.health"] = nil
  return report_of(function() require("nvim-ide.health").check() end)
end

describe("nvim-ide.health", function()
  after_each(function()
    package.loaded["config.java.jdk"] = nil
    package.loaded["nvim-ide.health"] = nil
    H.cleanup()
  end)

  it("reports a section for each subject", function()
    -- Missing a section is silent: checkhealth prints what it is given, so a
    -- subject that stops being reported simply disappears from the report.
    local report = check()
    local sections = vim.tbl_map(function(e) return e.msg end, matching(report, "start", ""))
    assert.same({
      "Platform",
      "Java (jdtls)",
      "LSP file watching",
      "Formatters",
      "LSP file operations",
    }, sections)
  end)

  describe("Java", function()
    it("errors when no JDK 21+ was found", function()
      -- The whole reason this file exists. jdtls refuses to launch below 21, so
      -- this is not advice — Java completion is off, and ftplugin/java.lua now
      -- declines to start the server at all.
      fake_jdk({ { path = "/opt/java-17", major = 17 } })
      local report = check()
      assert.is_true(has(report, "error", "no JDK 21+"))
      -- The 17 is still listed: it is a valid runtime for a project that targets
      -- 17, just not something jdtls can run on.
      assert.is_true(has(report, "info", "/opt/java-17"))
    end)

    it("errors when no JDK was found at all", function()
      fake_jdk({})
      local report = check()
      assert.is_true(has(report, "error", "no JDK found"))
    end)

    it("names the JDK jdtls will launch on when one qualifies", function()
      -- The launcher choice is invisible otherwise, and "which java is jdtls
      -- actually using" is the first question any Java LSP problem raises.
      fake_jdk({ { path = "/opt/java-25", major = 25 }, { path = "/opt/java-17", major = 17 } })
      local report = check()
      assert.is_true(has(report, "ok", "Java 25 (/opt/java-25)"))
      assert.is_true(has(report, "info", "JavaSE-25, JavaSE-17"))
    end)

    it("says why a newer JDK than the launcher's is not being used", function()
      -- Without this line the report reads as a discovery bug: Java 26 is listed
      -- two lines above and the server is running on 25. The host JVM is capped
      -- at the newest LTS deliberately.
      fake_jdk({ { path = "/opt/java-26", major = 26 }, { path = "/opt/java-25", major = 25 } })
      local report = check()
      assert.is_true(has(report, "ok", "Java 25 (/opt/java-25)"))
      assert.is_true(has(report, "info", "Java 26 is newer but not LTS"))
      -- Still registered, so a project can target it.
      assert.is_true(has(report, "info", "JavaSE-26, JavaSE-25"))
    end)

    it("says nothing about LTS when the launcher is already the newest JDK", function()
      -- The common case; a note explaining a choice that was never made would be
      -- noise in a report whose whole job is to be scanned quickly.
      fake_jdk({ { path = "/opt/java-25", major = 25 } })
      local report = check()
      assert.is_false(has(report, "info", "not LTS"))
    end)

    it("errors when mason's jdtls launcher is missing", function()
      local real = vim.fn.executable
      H.stub(vim.fn, "executable", function(path)
        if type(path) == "string" and path:find("mason/bin/jdtls", 1, true) then return 0 end
        return real(path)
      end)
      local report = check()
      assert.is_true(has(report, "error", "jdtls not installed"))
    end)

    it("warns per missing payload, with what each absence costs", function()
      -- These are the silent ones: jdtls starts and looks completely healthy
      -- without any of them, and each absence removes a feature rather than
      -- raising an error, so nothing else ever says which.
      H.stub(vim.uv, "fs_stat", function() return nil end)
      local report = check()
      for _, expected in ipairs({
        { "Lombok", "unresolved" },
        { "java-debug-adapter", "breakpoints" },
        { "java-test", "tests" },
        { "vscode-spring-boot-tools", "Spring" },
      }) do
        local found = matching(report, "warn", expected[1])
        assert.equals(1, #found, expected[1] .. " should warn exactly once")
        assert.is_true(
          found[1].msg:find(expected[2], 1, true) ~= nil,
          expected[1] .. " should say what its absence costs, got: " .. found[1].msg
        )
        -- Advice is the actionable half; a warning with no fix is just noise.
        assert.is_true(type(found[1].advice) == "table" and #found[1].advice > 0)
      end
    end)
  end)

  describe("LSP file watching", function()
    local watch = require("vim._watch")
    local watchfiles = require("vim.lsp._watchfiles")

    it("passes on the recursive fs_event backend", function()
      H.stub(watchfiles, "_watchfunc", watch.watch)
      assert.is_true(has(check(), "ok", "recursive fs_event"))
    end)

    it("passes on the inotifywait backend", function()
      H.stub(watchfiles, "_watchfunc", watch.inotify)
      assert.is_true(has(check(), "ok", "inotifywait"))
    end)

    it("warns on the per-directory fallback and says what it breaks", function()
      -- nvim picks this on Linux when inotifywait is absent, and it is the one
      -- real behavioural difference between this config on macOS and on Linux:
      -- jdtls can miss a newly created .java file entirely, so completion in it
      -- stays empty. Nothing in the editor says so.
      H.stub(watchfiles, "_watchfunc", watch.watchdirs)
      local found = matching(check(), "warn", "per-directory")
      assert.equals(1, #found)
      assert.is_true(
        table.concat(found[1].advice, " "):find("newly created", 1, true) ~= nil,
        "the advice should name the new-file symptom"
      )
    end)
  end)

  describe("LSP file operations", function()
    --- Stand in for the attached clients. Only the two fields the check reads,
    --- because a real vim.lsp.Client here would be a client without a server:
    --- server_capabilities is whatever came back from initialize, and faking
    --- that negotiation is the whole point of the case.
    local function fake_clients(clients)
      H.stub(vim.lsp, "get_clients", function() return clients end)
    end

    it("says nothing is attached rather than nothing is supported", function()
      -- The common case on a `:checkhealth` run from a scratch buffer, and the
      -- two readings are opposite: "no server here" is fine, "server here
      -- without willRename" is the bug this section exists for.
      fake_clients({})
      assert.is_true(has(check(), "info", "no language server attached"))
    end)

    it("passes when the server negotiated willRename", function()
      fake_clients({
        {
          name = "jdtls",
          server_capabilities = { workspace = { fileOperations = { willRename = {} } } },
        },
      })
      assert.is_true(has(check(), "ok", "jdtls: willRename"))
    end)

    it("warns when jdtls attached without it, and says what breaks", function()
      -- jdtls advertises willRename only if the client asked for it first
      -- (InitHandler.isWorkspaceWillRenameFilesSupported), so this is exactly
      -- what a stale lua/config/lsp/capabilities.lua looks like from here — and the
      -- only other symptom is that a package move stops compiling.
      fake_clients({ { name = "jdtls", server_capabilities = {} } })
      local found = matching(check(), "warn", "jdtls attached without willRename")
      assert.equals(1, #found)
      assert.is_true(
        table.concat(found[1].advice, " "):find("capabilities.lua", 1, true) ~= nil,
        "the advice should name where the capability is built"
      )
    end)

    it("does not warn about a server that simply has no file operations", function()
      -- lua_ls, ts_ls and emmet are the normal case; reporting them would make
      -- the section noise on every non-Java buffer.
      fake_clients({ { name = "lua_ls", server_capabilities = {} } })
      local report = check()
      assert.equals(0, #matching(report, "warn", "willRename"))
      assert.is_true(has(report, "info", "no attached server implements file operations"))
    end)
  end)

  describe("install hints", function()
    it("suggests apt on a Debian machine and never brew", function()
      -- A macOS `brew install` line on a Linux box is worse than no hint: it
      -- reads as authoritative and cannot work.
      fake_jdk({})
      H.stub(vim.fn, "has", function(f) return f == "mac" and 0 or 1 end)
      local real = vim.fn.executable
      H.stub(vim.fn, "executable", function(c) return c == "apt" and 1 or real(c) end)
      local advice = table.concat(matching(check(), "error", "no JDK found")[1].advice, "\n")
      assert.is_true(advice:find("apt install openjdk-21-jdk", 1, true) ~= nil, advice)
      assert.is_nil(advice:find("brew", 1, true))
    end)

    it("suggests brew on macOS", function()
      fake_jdk({})
      H.stub(vim.fn, "has", function(f) return f == "mac" and 1 or 0 end)
      local advice = table.concat(matching(check(), "error", "no JDK found")[1].advice, "\n")
      assert.is_true(advice:find("brew install openjdk@21", 1, true) ~= nil, advice)
    end)
  end)
end)
