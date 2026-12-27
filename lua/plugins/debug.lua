return {
  -- Core DAP
  {
    "mfussenegger/nvim-dap",
    -- No `event`: loaded by the keys below or by the first require("dap") from
    -- anywhere (ftplugin/java.lua, config.run.runner, neotest). It used to load
    -- on VeryLazy so mason-nvim-dap would install the adapters at startup, which
    -- cost a ~150ms freeze just after launch in every session. The adapters are
    -- installed by mason-tool-installer now (lua/plugins/lsp.lua), in the
    -- background, the same as the formatters.
    dependencies = {
      -- UI
      { "rcarriga/nvim-dap-ui", dependencies = { "nvim-neotest/nvim-nio" } },
      -- Inline variable values while debugging
      "theHamsta/nvim-dap-virtual-text",
      -- Mason bridge (auto-installs DAP adapters)
      "jay-babu/mason-nvim-dap.nvim",
    },
    config = function()
      local dap    = require("dap")
      local dapui  = require("dapui")

      -- ── Mason: auto-install DAP adapters ─────────────────────────────
      require("mason-nvim-dap").setup({
        ensure_installed = { "java-debug-adapter", "java-test", "js-debug-adapter" },
        automatic_installation = true,
        handlers = {},
      })

      -- ── DAP UI ───────────────────────────────────────────────────────
      dapui.setup({
        icons = { expanded = "", collapsed = "", current_frame = "" },
        layouts = {
          {
            elements = {
              { id = "scopes",      size = 0.4 },
              { id = "breakpoints", size = 0.2 },
              { id = "stacks",      size = 0.2 },
              { id = "watches",     size = 0.2 },
            },
            size = 40,
            position = "left",
          },
          {
            elements = { { id = "console", size = 0.6 }, { id = "repl", size = 0.4 } },
            size = 12,
            position = "bottom",
          },
        },
      })

      -- Auto open/close UI with session. noDebug (run-without-debugging)
      -- sessions are skipped on close: a quick console app can finish and
      -- terminate within ~1s of launch, so auto-closing on terminate/exit
      -- tears the panel down before its console output is even visible —
      -- it stays open afterward instead, until manually toggled/reused.
      dap.listeners.after.event_initialized["dapui"]  = function() dapui.open() end
      dap.listeners.before.event_terminated["dapui"]  = function(session)
        if not (session and session.config and session.config.noDebug) then
          dapui.close()
        end
      end
      dap.listeners.before.event_exited["dapui"]      = function(session)
        if not (session and session.config and session.config.noDebug) then
          dapui.close()
        end
      end

      -- ── Inline variable values ────────────────────────────────────────
      require("nvim-dap-virtual-text").setup({
        commented = true,
      })

      -- ── TypeScript / JavaScript ───────────────────────────────────────
      local js_adapter = vim.fn.stdpath("data") .. "/mason/packages/js-debug-adapter"
      if vim.fn.isdirectory(js_adapter) == 1 then
        local js_debug_server = {
          type = "server",
          host = "localhost",
          port = "${port}",
          executable = {
            command = "node",
            args = { js_adapter .. "/js-debug/src/dapDebugServer.js", "${port}" },
          },
        }
        require("dap").adapters["pwa-node"] = js_debug_server
        require("dap").adapters["pwa-chrome"] = js_debug_server

        for _, lang in ipairs({ "typescript", "javascript", "typescriptreact", "javascriptreact" }) do
          dap.configurations[lang] = {
            {
              type    = "pwa-node",
              request = "launch",
              name    = "Launch file",
              program = "${file}",
              cwd     = "${workspaceFolder}",
              sourceMaps = true,
              outFiles = { "${workspaceFolder}/dist/**/*.js" },
            },
            {
              type      = "pwa-node",
              request   = "attach",
              name      = "Attach to process",
              processId = require("dap.utils").pick_process,
              cwd       = "${workspaceFolder}",
            },
            {
              type    = "pwa-chrome",
              request = "launch",
              name    = "Launch Chrome against ng serve (localhost:4200)",
              url     = "http://localhost:4200",
              webRoot = "${workspaceFolder}",
              sourceMaps = true,
            },
          }
        end
      end

      -- ── Signs ─────────────────────────────────────────────────────────
      vim.fn.sign_define("DapBreakpoint",          { text = "●", texthl = "DiagnosticError" })
      vim.fn.sign_define("DapBreakpointCondition", { text = "◆", texthl = "DiagnosticWarn" })
      vim.fn.sign_define("DapStopped",             { text = "▶", texthl = "DiagnosticOk", linehl = "CursorLine" })

      -- Synchronous, so anything that registers adapters on load (the java
      -- adapter in ftplugin/java.lua) is in place before the require("dap") that
      -- loaded this returns, and the F5 that triggered it finds them. lazy's own
      -- User LazyLoad would be too late: it is vim.schedule'd (lazy/core/loader.lua).
      vim.api.nvim_exec_autocmds("User", { pattern = "NvimDapLoaded", modeline = false })
    end,
    keys = {
      { "<F5>",  function() require("dap").continue() end,          desc = "Debug: Continue" },
      { "<F6>",  function() require("dap").step_over() end,         desc = "Debug: Step over" },
      { "<F7>",  function() require("dap").step_into() end,         desc = "Debug: Step into" },
      { "<F8>",  function() require("dap").step_out() end,          desc = "Debug: Step out" },
      { "<F9>",  function() require("dap").toggle_breakpoint() end, desc = "Debug: Toggle breakpoint" },
      { "<F10>", function() require("dap").terminate() end,         desc = "Debug: Terminate" },
      { "<F11>", function() require("dapui").toggle() end,          desc = "Debug: Toggle UI" },
      { "<S-F9>", function()
        require("dap").set_breakpoint(vim.fn.input("Breakpoint condition: "))
      end, desc = "Debug: Conditional breakpoint" },
      { "<C-F5>", function() require("dap").run_last() end,         desc = "Debug: Run last" },
      -- VS Code's "Run and Debug" view, which is the panel F11 already toggles.
      -- The F-key stepping layout above is NOT changed to match VS Code's
      -- (F10 step over / F11 step into / Shift+F11 step out): F10 and F11 are
      -- overridden per-buffer by ftplugin/java.lua for the test runners, so
      -- moving the stepping keys onto them would make stepping work everywhere
      -- except in Java — the language this config is mostly for.
      { "<C-S-d>", function() require("dapui").toggle() end,        desc = "Run and debug view" },
    },
  },
}
