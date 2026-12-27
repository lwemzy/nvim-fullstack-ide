return {
  -- ── Project-wide Find & Replace ─────────────────────────────────────────
  {
    "MagicDuck/grug-far.nvim",
    config = function()
      require("grug-far").setup({
        resultsSeparatorLineChar = "─",
        spinnerStates = { "⣾", "⣽", "⣻", "⢿", "⡿", "⣟", "⣯", "⣷" },
      })
    end,
    -- <C-S-h> is VS Code's "Replace in Files", and it is a `keys` entry rather
    -- than a line in lua/config/core/keymaps.lua so that it stays a lazy-load trigger
    -- like <M-f>: a require() from keymaps.lua would work (lazy hooks require)
    -- but would not tell lazy that this plugin is wanted.
    keys = {
      { "<M-f>", function() require("grug-far").open() end,                                             desc = "Find & Replace (project)" },
      { "<M-f>", function() require("grug-far").open({ prefills = { search = vim.fn.expand("<cword>") } }) end, mode = "v", desc = "Find & Replace (word)" },
      { "<C-S-h>", function() require("grug-far").open() end,                                           desc = "Replace in files" },
    },
  },

  -- ── Harpoon: pin & jump to frequent files ────────────────────────────────
  {
    "ThePrimeagen/harpoon",
    branch = "harpoon2",
    -- VeryLazy, not `keys`: the Alt+a / Alt+h / Alt+F1..F4 bindings are set
    -- inside config below, and moving them into a lazy `keys` list would make
    -- the list the load trigger *and* the mapping, duplicating what config
    -- already does. VeryLazy loads it just after startup instead, which keeps
    -- the keys defined by the time any of them can be pressed.
    event = "VeryLazy",
    dependencies = { "nvim-lua/plenary.nvim" },
    config = function()
      local harpoon = require("harpoon")
      harpoon:setup({
        settings = {
          save_on_toggle = true,
          sync_on_ui_close = true,
        },
      })

      vim.keymap.set("n", "<M-a>",  function() harpoon:list():add() end,          { desc = "Harpoon: Add file" })
      vim.keymap.set("n", "<M-h>",  function() harpoon.ui:toggle_quick_menu(harpoon:list()) end, { desc = "Harpoon: Menu" })
      vim.keymap.set("n", "<M-F1>", function() harpoon:list():select(1) end,     { desc = "Harpoon: File 1" })
      vim.keymap.set("n", "<M-F2>", function() harpoon:list():select(2) end,     { desc = "Harpoon: File 2" })
      vim.keymap.set("n", "<M-F3>", function() harpoon:list():select(3) end,     { desc = "Harpoon: File 3" })
      vim.keymap.set("n", "<M-F4>", function() harpoon:list():select(4) end,     { desc = "Harpoon: File 4" })
    end,
  },

  -- ── HTTP Client (REST API testing from .http files) ──────────────────────
  {
    "mistweaverco/kulala.nvim",
    ft = { "http", "rest" },
    config = function()
      require("kulala").setup({
        default_view       = "body",
        view_headers       = false,
        show_icons         = "on_request",
        contenttypes = {
          ["application/json"] = { ft = "json", formatter = { "jq", "." } },
        },
      })
    end,
    keys = {
      { "<M-Return>", function() require("kulala").run() end,          ft = "http", desc = "HTTP: Run request" },
      { "<M-p>",      function() require("kulala").jump_prev() end,    ft = "http", desc = "HTTP: Prev request" },
      { "<M-n>",      function() require("kulala").jump_next() end,    ft = "http", desc = "HTTP: Next request" },
      { "<M-c>",      function() require("kulala").copy() end,         ft = "http", desc = "HTTP: Copy as curl" },
    },
  },

  -- ── Breadcrumbs (Class > method > line in winbar) ────────────────────────
  {
    "utilyre/barbecue.nvim",
    -- barbecue is what attaches nvim-navic to each LSP client, so it has to
    -- exist before the first LspAttach or the winbar stays empty for that
    -- buffer. User FileShown (lua/config/core/autocmds.lua) is one tick after
    -- the first BufReadPost; LspAttach waits for the server's `initialize`
    -- reply, which no server here answers inside a tick (jdtls takes seconds),
    -- so it still lands first, and the breadcrumbs no longer delay the text.
    event = { "User FileShown", "BufNewFile" },
    dependencies = {
      "SmiteshP/nvim-navic",
      "nvim-tree/nvim-web-devicons",
    },
    config = function()
      -- barbecue attaches nvim-navic to every client advertising
      -- documentSymbolProvider, and navic only supports ONE client per buffer —
      -- so the second such client on a buffer logs "Failed to attach to <x> for
      -- current buffer. Already attached to <y>". That is purely cosmetic (the
      -- first client already supplies complete breadcrumbs), but the noise
      -- previously drove real config damage: it was the stated reason ts_ls was
      -- disabled in Angular projects, which cost those projects all TypeScript
      -- intelligence (see lua/plugins/lsp.lua). Silence the message instead of
      -- contorting the LSP setup around it.
      vim.g.navic_silence = true

      require("barbecue").setup({
        theme = "auto",
        show_modified = true,
        show_dirname  = false,
        show_basename = true,
        exclude_filetypes = { "NvimTree", "toggleterm", "terminal" },
        symbols = {
          separator = "",
        },
      })
    end,
  },

  -- ── Better Code Folding ──────────────────────────────────────────────────
  {
    "kevinhwang91/nvim-ufo",
    -- ~25ms of requires at startup for something that only decorates a loaded
    -- buffer. BufReadPost rather than BufReadPre: ufo wants a buffer with
    -- contents to compute fold ranges for, and the zR/zM maps below land with it.
    event = { "BufReadPost", "BufNewFile" },
    dependencies = { "kevinhwang91/promise-async" },
    config = function()
      vim.o.foldlevel     = 99
      vim.o.foldlevelstart = 99
      vim.o.foldenable    = true

      require("ufo").setup({
        provider_selector = function(_, filetype, _)
          local map = {
            -- treesitter, not lsp: jdtls's FoldingRangeHandler hits a
            -- long-standing JDT-core Scanner bug (source index -1 out of
            -- bounds) on certain documents — eclipse.jdt.ls #990, #1419,
            -- #1815, vscode-java #1644. ufo's lsp provider doesn't catch a
            -- live RPC error from that request (only falls back to indent
            -- when the server lacks the capability at all), so the crash
            -- surfaced client-side as an unhandled promise rejection dump.
            -- Not asking jdtls for folding ranges avoids the bug entirely;
            -- the java treesitter parser is already ensure_installed.
            java       = { "treesitter", "indent" },
            typescript = { "lsp", "indent" },
            javascript = { "lsp", "indent" },
            lua        = { "treesitter", "indent" },
          }
          return map[filetype] or { "indent", "marker" }
        end,
      })

      vim.keymap.set("n", "zR", require("ufo").openAllFolds,  { desc = "Open all folds" })
      vim.keymap.set("n", "zM", require("ufo").closeAllFolds, { desc = "Close all folds" })
    end,
  },

  -- ── Markdown: inline rendering inside the buffer ────────────────────────
  {
    "MeanderingProgrammer/render-markdown.nvim",
    dependencies = { "nvim-treesitter/nvim-treesitter", "nvim-tree/nvim-web-devicons" },
    ft = { "markdown" },
    config = function()
      require("render-markdown").setup({
        heading = { enabled = true },
        code    = { enabled = true, style = "full" },
        bullet  = { enabled = true },
        checkbox = { enabled = true },
        table   = { enabled = true },
        link    = { enabled = true },
      })
    end,
    keys = {
      { "<M-p>", "<cmd>RenderMarkdown toggle<CR>", ft = "markdown", desc = "Markdown: Toggle render" },
    },
  },

  -- ── Markdown: inline Mermaid diagrams ────────────────────────────────────
  -- image.nvim is the rendering backend (actual pixels on screen); diagram.nvim
  -- extracts ```mermaid fences and shells out to mmdc to rasterize them, then
  -- hands the PNG to image.nvim. Backend "kitty": Ghostty implements the Kitty
  -- graphics protocol, so this needs no Überzug++/sixel fallback here. The
  -- default processor (magick_cli) just needs ImageMagick's CLI, already on
  -- this machine — no luarocks, no `build` step.
  --
  -- Requires mmdc on PATH (`npm i -g @mermaid-js/mermaid-cli`) and a working
  -- Chromium/Chrome for mmdc's own headless rendering — it found this
  -- machine's system google-chrome without any extra config.
  {
    "3rd/image.nvim",
    build = false,
    ft = { "markdown" },
    opts = {
      backend = "kitty",
    },
  },
  {
    "3rd/diagram.nvim",
    dependencies = { "3rd/image.nvim" },
    ft = { "markdown" },
    config = function()
      require("diagram").setup({
        integrations = {
          require("diagram.integrations.markdown"),
        },
        renderer_options = {
          mermaid = { theme = "dark" },
        },
      })
    end,
    keys = {
      {
        "<leader>mv",
        function() require("diagram").show_diagram_hover() end,
        mode = "n",
        ft = "markdown",
        desc = "Markdown: View diagram at cursor",
      },
    },
  },

  -- ── Multi-cursor editing ─────────────────────────────────────────────────
  {
    "mg979/vim-visual-multi",
    -- VeryLazy: vim-visual-multi is a classic vimscript plugin that installs its
    -- own <C-n> mapping when sourced, so it has to load rather than be keyed.
    -- `init` still runs before that (lazy guarantees it), which is what lets
    -- VM_maps below be read.
    event = "VeryLazy",
    init = function()
      -- Ctrl+N selects next occurrence (default — works in normal mode)
      --
      -- Add Cursor Down/Up are Ctrl+Alt+arrow, which is what VS Code uses, and
      -- not Alt+arrow, which is VS Code's *move line* and is what
      -- lua/config/core/keymaps.lua binds it to. That used to be a silent conflict in
      -- this config's favour-of-nobody way: this plugin loads at VeryLazy, i.e.
      -- after keymaps.lua has run, so VM took Alt+Up/Down and the move-line keys
      -- next to <M-j>/<M-k> did nothing at all.
      vim.g.VM_maps = {
        ["Find Under"]         = "<C-n>",
        ["Find Subword Under"] = "<C-n>",
        ["Select All"]         = "<M-n>",
        ["Add Cursor Down"]    = "<C-M-Down>",
        ["Add Cursor Up"]      = "<C-M-Up>",
      }
    end,
  },

  -- ── .env file syntax support ─────────────────────────────────────────────
  {
    "ellisonleao/dotenv.nvim",
    -- VeryLazy: enable_on_load pulls the project's .env into the environment,
    -- which matters to things started from the editor (:Run, the debug adapters)
    -- and not to startup itself.
    event = "VeryLazy",
    config = function()
      require("dotenv").setup({
        enable_on_load = true,
        verbose        = false,
      })
    end,
  },

  -- ── Session management: auto-save/restore per project dir ────────────────
  {
    "folke/persistence.nvim",
    event = "BufReadPre",
    opts = {},
    keys = {
      { "<leader>uqs", function() require("persistence").load() end,                          desc = "Restore session" },
      { "<leader>uql", function() require("persistence").load({ last = true }) end,            desc = "Restore last session" },
      { "<leader>uqd", function() require("persistence").stop() end,                           desc = "Don't save session" },
    },
  },
}
