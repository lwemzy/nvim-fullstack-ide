-- ftplugin/java.lua — the jdtls launch configuration.
--
-- jdtls is never actually started here. `jdtls.start_or_attach(config)` is the
-- last thing the ftplugin does, so spying on it captures the fully assembled
-- config and every decision that went into it: the resolved root, the derived
-- workspace dir, the JVM args, the settings table, the OSGi bundle list. That
-- makes almost all of a 509-line file testable in milliseconds instead of the
-- ~30s a real server start costs, and without depending on whether this machine
-- has finished importing a Gradle project.
--
-- on_attach is exercised by calling the captured function with a real (fake)
-- client, which is exactly what nvim would do.

local H = require("helpers")
local fake_lsp = require("helpers.fake_lsp")

local MASON_JDTLS = vim.fn.stdpath("data") .. "/mason/bin/jdtls"

describe("ftplugin/java.lua", function()
  local jdtls, captured, notifications
  -- One permanent no-op, installed on first use and never restored, under the
  -- per-test H.spy below (H.spy saves whatever it finds, so it restores *this*).
  --
  -- The per-test spy alone is not enough to hold the promise in the header, and
  -- the gap is JdtlsClean: it defers its restart until every client detaches,
  -- with an 8s fail-safe, and the two tests that leave a client attached on
  -- purpose finish long before that timer. The restart then re-sources the
  -- ftplugin for real, after after_each has already restored the spy — measured
  -- 2 live Eclipse JDT LS JVMs (~800MB) per run, each surviving until this
  -- file's nvim exits, from a spec that starts no server at all.
  local launch_blocked = false

  --- A minimal Java project: a root marker and one source file. Deliberately
  --- NOT the spring-gradle fixture — a Spring build file makes plugins/java.lua
  --- start the Spring Boot language server, which is a different spec's subject.
  local function java_project(name, class)
    local dir = H.tmpdir(name or "javaproj")
    vim.fn.mkdir(dir .. "/.git", "p")
    H.write(dir .. "/src/main/java/com/example/" .. (class or "App") .. ".java", {
      "package com.example;",
      "",
      "public class " .. (class or "App") .. " {",
      "  public String greeting() {",
      "    return \"hello\";",
      "  }",
      "}",
    })
    return dir
  end

  --- Open a .java file with the real filetype-detection path, capturing the
  --- config the ftplugin would have handed jdtls.
  local function open_java(dir, class)
    local path = dir .. "/src/main/java/com/example/" .. (class or "App") .. ".java"
    local buf
    notifications = H.capture_notifications(function()
      buf = H.edit(path)
    end)
    return buf, path
  end

  before_each(function()
    if vim.fn.executable(MASON_JDTLS) == 0 then
      return H.skip("mason jdtls is not installed; run :MasonInstall jdtls")
    end
    H.load_plugin("nvim-jdtls")
    H.disable_autosave()

    jdtls = require("jdtls")
    if not launch_blocked then
      launch_blocked = true
      jdtls.start_or_attach = function() end
    end
    captured = nil
    -- Intercept the launch. Without this the spec would start a real Eclipse
    -- JDT LS per project, each with its own workspace and multi-second import.
    H.spy(jdtls, "start_or_attach", function(config)
      captured = config
    end)
    -- setup_dap registers real DAP adapters; the ftplugin already pcall-wraps
    -- it, so suppressing it changes nothing about what is under test.
    H.spy(jdtls, "setup_dap")
  end)

  after_each(function()
    H.cleanup()
  end)

  describe("preconditions", function()
    it("refuses to start and warns when mason's jdtls is missing", function()
      local real_executable = vim.fn.executable
      H.stub(vim.fn, "executable", function(path)
        if path == MASON_JDTLS then return 0 end
        return real_executable(path)
      end)

      open_java(java_project("nojdtls"))

      -- Starting the launcher when it does not exist produces a stream of
      -- unreadable job errors instead of one actionable message.
      assert.is_nil(captured)
      local warned = false
      for _, n in ipairs(notifications) do
        if type(n.msg) == "string" and n.msg:find("jdtls not installed", 1, true) then
          warned = true
        end
      end
      assert.is_true(warned)
    end)

    it("refuses to start and errors when no JDK 21+ was found", function()
      -- It used to warn and start anyway. The launcher then aborted on its own
      -- ("jdtls requires at least Java 21", mason/packages/jdtls/bin/jdtls.py),
      -- leaving a client that attached and immediately exited — so the visible
      -- symptom was Java completion silently absent, with a one-line startup
      -- warning as the only clue. Safe to treat as fatal now that config.java.jdk also
      -- considers bare `java` on PATH, which is the launcher's own fallback: nil
      -- here means nothing on this machine can run jdtls.
      package.loaded["config.java.jdk"] = nil
      local jdk = require("config.java.jdk")
      -- list(), not server_jdk(): everything else in that module reads through
      -- it, so this is "the machine has no JDK" rather than "one function was
      -- told to say no", and the real selection code still runs.
      H.stub(jdk, "list", function() return {} end)

      open_java(java_project("nojdk"))

      assert.is_nil(captured)
      local level
      for _, n in ipairs(notifications) do
        if type(n.msg) == "string" and n.msg:find("no JDK 21+", 1, true) then
          level = n.level
        end
      end
      -- ERROR, not WARN: nothing about Java works, and the message carries the
      -- per-platform install command that fixes it.
      assert.equals(vim.log.levels.ERROR, level)
    end)
  end)

  describe("project root and workspace", function()
    it("derives the root from the buffer's path, not the cwd", function()
      local dir = java_project("rooted")
      open_java(dir)
      assert.is_not_nil(captured)
      assert.equals(vim.fn.resolve(dir), vim.fn.resolve(captured.root_dir))
    end)

    it("passes -data with a per-project workspace under stdpath('data')", function()
      open_java(java_project("wsdir"))
      local cmd = captured.cmd
      local data_index
      for i, arg in ipairs(cmd) do
        if arg == "-data" then data_index = i end
      end
      -- Single-dash -data: the jdtls launcher does not accept --data, and getting
      -- this wrong means every project shares the default workspace.
      assert.is_not_nil(data_index)
      local workspace = cmd[data_index + 1]
      assert.is_not_nil(workspace)
      assert.is_true(
        workspace:find(vim.fn.stdpath("data") .. "/jdtls-workspaces/", 1, true) == 1,
        "workspace should live under stdpath('data')/jdtls-workspaces, got " .. workspace
      )
      -- It must already exist: LaunchingPlugin cannot save install info into a
      -- missing -data dir.
      assert.equals(1, vim.fn.isdirectory(workspace))
    end)

    it("gives two different projects two different workspaces", function()
      open_java(java_project("proj-a"))
      local first = captured.cmd[#captured.cmd]
      open_java(java_project("proj-b"))
      local second = captured.cmd[#captured.cmd]
      -- An Eclipse -data workspace is single-JVM (.metadata/.lock). Two clients
      -- sharing one means the second never reaches ServiceReady — no completions
      -- at all, stuck "Building…" — or both corrupt the same index.
      assert.not_equals(first, second)
    end)

    it("distinguishes two projects that share a basename", function()
      -- The sha suffix exists for exactly this case: two directories both called
      -- `demo`, which a basename-only workspace name would collide.
      local a = H.tmpdir("same-a") .. "/demo"
      local b = H.tmpdir("same-b") .. "/demo"
      for _, dir in ipairs({ a, b }) do
        vim.fn.mkdir(dir .. "/.git", "p")
        H.write(dir .. "/src/main/java/com/example/App.java", { "package com.example;", "public class App {}" })
      end

      open_java(a)
      local first = captured.cmd[#captured.cmd]
      open_java(b)
      local second = captured.cmd[#captured.cmd]

      assert.equals("demo", vim.fn.fnamemodify(first, ":t"):gsub("%-%x+$", ""))
      assert.not_equals(first, second)
    end)
  end)

  describe("launcher command", function()
    before_each(function()
      open_java(java_project("cmd"))
    end)

    it("invokes mason's jdtls launcher", function()
      assert.equals(MASON_JDTLS, captured.cmd[1])
    end)

    it("sets the GC JVM args", function()
      -- G1 with a throughput-biased GCTimeRatio is what keeps a large Gradle
      -- project's import from thrashing; passed as --jvm-arg because the launcher
      -- is a python wrapper, not the JVM.
      assert.is_true(vim.tbl_contains(captured.cmd, "--jvm-arg=-XX:+UseG1GC"))
      assert.is_true(vim.tbl_contains(captured.cmd, "--jvm-arg=-XX:GCTimeRatio=4"))
    end)
    it("pins the launcher to a discovered JDK 21+ when one exists", function()
      local newest = require("config.java.jdk").server_jdk(21)
      local found
      for _, arg in ipairs(captured.cmd) do
        found = found or arg:match("^%-%-java%-executable=(.*)$")
      end
      if not newest then
        -- jdtls 1.60+ hard-refuses to launch below Java 21, so on a machine with
        -- nothing suitable the flag must be absent rather than pointing at a JDK
        -- that would be rejected.
        assert.is_nil(found)
        return H.skip("no JDK 21+ on this machine")
      end
      -- The launcher only honours $JAVA_HOME or bare `java` on PATH, so a
      -- keg-only Homebrew JDK is invisible to it without this flag.
      assert.equals(newest.path .. "/bin/java", found)
    end)

    it("attaches the lombok javaagent, or warns that it could not", function()
      local agent
      for _, arg in ipairs(captured.cmd) do
        agent = agent or arg:match("^%-%-jvm%-arg=%-javaagent:(.*lombok%.jar)$")
      end
      if agent then
        -- Standalone jdtls needs the -javaagent explicitly: the
        -- java.jdt.ls.lombokSupport.enabled setting is VS Code-only. Without it
        -- every @Data/@Getter/@Builder member is an unresolved symbol.
        assert.equals(1, vim.fn.filereadable(agent))
      else
        local warned = false
        for _, n in ipairs(notifications) do
          if type(n.msg) == "string" and n.msg:find("lombok.jar not found", 1, true) then
            warned = true
          end
        end
        -- Silence was the original bug: the agent path was wrong and wired with
        -- `and ... or nil`, so Lombok projects were simply broken with no clue.
        assert.is_true(warned, "missing lombok.jar must be reported, not silent")
      end
    end)
  end)

  describe("heap sizing", function()
    --- The -Xmx value the ftplugin chose, in MB.
    local function heap_mb(total_gb, constrained_gb)
      local gb = 1024 * 1024 * 1024
      H.stub(vim.uv, "get_total_memory", function() return total_gb * gb end)
      H.stub(vim.uv, "get_constrained_memory", function()
        return (constrained_gb or 0) * gb
      end)
      -- The heap is computed at ftplugin load time, so the stubs have to be in
      -- place before the buffer is opened, not before start_or_attach.
      open_java(java_project("heap-" .. total_gb .. "-" .. (constrained_gb or 0)))
      for _, arg in ipairs(captured.cmd) do
        local mb = arg:match("^%-%-jvm%-arg=%-Xmx(%d+)m$")
        if mb then return tonumber(mb) end
      end
      error("no -Xmx arg in: " .. vim.inspect(captured.cmd))
    end

    it("caps at 4G on a large machine", function()
      -- The previous hardcoded value. Anything from ~24GB up must be unchanged,
      -- so this is not a behaviour change for the machine it was tuned on.
      assert.equals(4096, heap_mb(64))
    end)

    it("scales down on a small machine", function()
      -- jdtls is one of several JVMs and node servers this config can run at
      -- once. On Linux an over-committed box does not degrade, it OOM-kills the
      -- largest RSS — jdtls — so Java completion dies mid-session with nothing
      -- in nvim to explain it.
      assert.equals(2730, heap_mb(16))
      assert.equals(1365, heap_mb(8))
    end)

    it("keeps a floor so a tiny machine still gets a usable heap", function()
      -- A heap that GCs hard still completes; one the machine cannot back does
      -- not start at all.
      assert.equals(512, heap_mb(2))
    end)

    it("obeys a cgroup limit over the host's total", function()
      -- Inside Docker or a devcontainer the host's RAM is not ours to spend, and
      -- get_total_memory still reports the host's. Exceeding the cgroup limit is
      -- an instant kill, not a slowdown.
      assert.equals(682, heap_mb(64, 4))
    end)
  end)

  describe("settings", function()
    before_each(function()
      open_java(java_project("settings"))
    end)

    it("registers every discovered JDK as a runtime", function()
      local jdk = require("config.java.jdk")
      assert.same(jdk.runtimes(), captured.settings.java.configuration.runtimes)
    end)

    it("hands Gradle the JDK homes as a command-line argument", function()
      local args = captured.settings.java.import.gradle.arguments
      local expected = "-Dorg.gradle.java.installations.paths="
        .. require("config.java.jdk").gradle_installation_paths()
      -- Must be `arguments`, not `jvmArguments`: jvmArguments demonstrably never
      -- reached the Gradle daemon, so a toolchain project imported with no
      -- classpath and completion returned nothing while the server looked fine.
      assert.is_true(vim.tbl_contains(args, expected))
      assert.is_nil(captured.settings.java.import.gradle.jvmArguments)
    end)

    it("uses the string-enum form of implementationCodeLens", function()
      -- The real jdtls key is singular and takes none|types|methods|all. The
      -- table form `implementationsCodeLens = { enabled = true }` matches nothing
      -- in Preferences, so the lenses never render.
      assert.equals("all", captured.settings.java.implementationCodeLens)
      assert.is_nil(captured.settings.java.implementationsCodeLens)
    end)

    it("formats with jdtls's built-in default profile, not a config-supplied one", function()
      -- No url/profile: jdtls then uses Eclipse's built-in formatter, and a
      -- project's own .settings/org.eclipse.jdt.core.prefs still applies. A url
      -- pointing at a profile here would override that for every project.
      local format = captured.settings.java.format
      assert.is_true(format.enabled)
      assert.is_nil(format.settings)
    end)

    it("enables parameter-name inlay hints", function()
      -- This is the only reason a Java buffer has any inlay hints to show; see
      -- tests/integration/inlay_hint_spec.lua for the ownership rules that
      -- decide whether they survive.
      assert.equals("all", captured.settings.java.inlayHints.parameterNames.enabled)
    end)

    it("keeps the full favoriteStaticMembers list", function()
      local favorites = captured.settings.java.completion.favoriteStaticMembers
      -- This setting REPLACES jdtls's defaults instead of extending them, so
      -- anything missing here is missing from static-import completion entirely.
      for _, required in ipairs({
        "org.junit.jupiter.api.Assertions.*",
        "org.junit.jupiter.api.Assumptions.*",
        "org.mockito.Mockito.*",
        "org.mockito.ArgumentMatchers.*",
        "org.hamcrest.Matchers.*",
      }) do
        assert.is_true(vim.tbl_contains(favorites, required), "missing " .. required)
      end
    end)

    it("leaves import order to jdtls's own default", function()
      -- The { "#", "" } layout came with the removed Google profile. Unset,
      -- jdtls uses its own default grouping: java, javax, org, com.
      assert.is_nil(captured.settings.java.completion.importOrder)
    end)

    it("organizes imports on save in an ordinary project", function()
      assert.is_true(captured.settings.java.saveActions.organizeImports)
    end)

    it("leaves import order to spring-javaformat in a project that applies it", function()
      -- Its formatter runs after the write and orders imports its own way, so
      -- jdtls reordering them on save too would make the two rewrite each other
      -- on every write.
      local dir = java_project("save-actions-spring")
      vim.fn.writefile({
        "plugins { id 'java'; id 'io.spring.javaformat' version '0.0.48' }",
      }, dir .. "/build.gradle")
      captured = nil
      open_java(dir)
      assert.is_false(captured.settings.java.saveActions.organizeImports)
    end)

    it("names the content provider by its registered plugin.xml id", function()
      -- Plain "fernflower" matches nothing; decompiled sources then never appear.
      assert.equals("fernflowerContentProvider", captured.settings.java.contentProvider.preferred)
    end)

    it("enables autobuild and automatic build-config updates", function()
      assert.is_true(captured.settings.java.autobuild.enabled)
      assert.equals("automatic", captured.settings.java.configuration.updateBuildConfiguration)
    end)

    it("hands the SAME settings table to initialize", function()
      -- Identity, not a copy: config.settings alone only reaches the server via
      -- didChangeConfiguration, which nvim sends AFTER initialize returns — by
      -- which point jdtls has already started its first project import with
      -- default preferences and failed to resolve the toolchain.
      assert.equals(captured.settings, captured.init_options.settings)
    end)
  end)

  describe("Gradle wrapper", function()
    local function gradle_settings() return captured.settings.java.import.gradle end

    --- A Gradle project whose wrapper pins `url`'s version, with `lines`
    --- written above the live key (comments, older URLs).
    local function wrapped(name, url, lines)
      local dir = java_project(name)
      H.write(dir .. "/settings.gradle", { "rootProject.name = '" .. name .. "'" })
      local props = vim.list_extend(vim.deepcopy(lines or {}), { "distributionUrl=" .. url })
      H.write(dir .. "/gradle/wrapper/gradle-wrapper.properties", props)
      return dir
    end

    local function no_gradle_on_path()
      local real = vim.fn.exepath
      H.stub(vim.fn, "exepath", function(name)
        if name == "gradle" then return "" end
        return real(name)
      end)
    end

    it("pins the project's own Gradle and turns the wrapper jar off", function()
      -- The 57369c0 fix, end to end: version alone does nothing, because jdtls
      -- reads it only when wrapper.enabled is false. That line shipped as
      -- `x and false or nil`, which is nil for every x.
      open_java(wrapped("pin", "https\\://services.gradle.org/distributions/gradle-9.8.2-bin.zip"))
      assert.same({ enabled = false }, gradle_settings().wrapper)
      assert.equals("9.8.2", gradle_settings().version)
      assert.is_nil(gradle_settings().home)
    end)

    it("reads pre-release versions whole and skips a commented-out older URL", function()
      open_java(wrapped("rc", "https\\://services.gradle.org/distributions/gradle-9.0-rc-1-all.zip", {
        "#distributionUrl=https\\://services.gradle.org/distributions/gradle-8.13-bin.zip",
        "distributionBase=GRADLE_USER_HOME",
      }))
      assert.equals("9.0-rc-1", gradle_settings().version)
    end)

    it("finds the wrapper above a nested settings.gradle", function()
      -- root_dir stops at the nearest settings.gradle, which an included build
      -- has below the directory that carries gradle/wrapper/.
      local outer = wrapped("outer", "https\\://services.gradle.org/distributions/gradle-9.8.2-bin.zip")
      H.write(outer .. "/inner/settings.gradle", { "rootProject.name = 'inner'" })
      H.write(outer .. "/inner/src/main/java/com/example/App.java", { "package com.example;", "public class App {}" })
      open_java(outer .. "/inner")
      assert.equals(vim.uv.fs_realpath(outer .. "/inner"), vim.uv.fs_realpath(captured.root_dir))
      assert.equals("9.8.2", gradle_settings().version)
    end)

    it("leaves the wrapper alone, and sends no wrapper key, when there is nothing to pin", function()
      no_gradle_on_path()
      local dir = java_project("nopin")
      H.write(dir .. "/settings.gradle", { "rootProject.name = 'nopin'" })
      open_java(dir)
      assert.is_nil(gradle_settings().wrapper)
      assert.is_nil(gradle_settings().version)
      -- An empty table here was encoded as "wrapper":[] — an array where jdtls
      -- reads an object.
      assert.is_nil(vim.json.encode(gradle_settings()):find('"wrapper"', 1, true))
    end)

    local function warned_about_gradle()
      for _, n in ipairs(notifications) do
        if type(n.msg) == "string" and n.msg:find("no `gradle` on PATH", 1, true) then return true end
      end
      return false
    end

    it("warns a Gradle build with nothing to pin", function()
      no_gradle_on_path()
      local dir = java_project("warn")
      H.write(dir .. "/build.gradle", { "plugins { id 'java' }" })
      open_java(dir)
      assert.is_true(warned_about_gradle())
    end)

    it("does not warn a Maven project about a Gradle fallback it can never hit", function()
      no_gradle_on_path()
      local dir = java_project("maven")
      H.write(dir .. "/pom.xml", { "<project></project>" })
      open_java(dir)
      assert.is_false(warned_about_gradle())
    end)
  end)

  describe("OSGi bundles", function()
    before_each(function()
      open_java(java_project("bundles"))
    end)

    it("excludes the plain runtime jars that break loadBundles", function()
      for _, jar in ipairs(captured.init_options.bundles) do
        -- These two are ordinary classpath jars, not OSGi bundles. Including
        -- either makes jdtls's loadBundles throw and abort the WHOLE list, which
        -- silently kills resolveMainClass and all DAP discovery.
        assert.is_nil(jar:match("runner%-jar%-with%-dependencies%.jar$"), jar)
        assert.is_nil(jar:match("jacocoagent%.jar$"), jar)
      end
    end)

    it("includes java-test bundles when the mason package is installed", function()
      local installed = vim.fn.glob(
        vim.fn.stdpath("data") .. "/mason/packages/java-test/extension/server/*.jar", true, true)
      if #installed == 0 then return H.skip("java-test not installed") end
      local has_test_bundle = false
      for _, jar in ipairs(captured.init_options.bundles) do
        has_test_bundle = has_test_bundle or jar:find("java-test", 1, true) ~= nil
      end
      assert.is_true(has_test_bundle)
    end)

    it("includes spring-boot's java extensions", function()
      local sb_ok, spring_boot = pcall(require, "spring_boot")
      if not sb_ok then return H.skip("spring-boot.nvim not available") end
      -- require()d rather than left to autocmd ordering, because lazy.nvim and
      -- the ftplugin race on FileType and the bundles must be present before
      -- jdtls initializes.
      for _, jar in ipairs(spring_boot.java_extensions()) do
        assert.is_true(vim.tbl_contains(captured.init_options.bundles, jar), "missing " .. jar)
      end
    end)

    it("drops an unreadable bundle instead of losing the whole list", function()
      -- One unreadable entry makes jdtls's loadBundles throw and abort the ENTIRE
      -- list, which silently takes resolveMainClass, debugging and test-running
      -- down with it — the same failure the test-jar exclusion above guards, from
      -- a different direction. And the entry can go missing without this config
      -- doing anything wrong: spring_boot.java_extensions() is somebody else's
      -- list, and a mason update replaces jars while a session is open.
      --
      -- The name-based exclusion above cannot cover this: it drops jars that
      -- exist but are not OSGi bundles, which is the opposite problem.
      local sb_ok, spring_boot = pcall(require, "spring_boot")
      if not sb_ok then return H.skip("spring-boot.nvim not available") end
      local ghost = H.tmpdir("ghost-bundle") .. "/vanished.jar"
      H.stub(spring_boot, "java_extensions", function() return { ghost } end)

      open_java(java_project("ghost"))

      assert.is_false(vim.tbl_contains(captured.init_options.bundles, ghost))
      -- The rest of the list survived, which is the whole point.
      assert.is_true(#captured.init_options.bundles > 0,
        "one bad entry emptied the bundle list")
      -- And it says WHICH one: an empty debug menu with no message is
      -- indistinguishable from "this project has no main class".
      local said
      for _, n in ipairs(notifications) do
        if n.msg:find("vanished.jar", 1, true) then said = n end
      end
      assert.is_not_nil(said, "dropped the bundle silently")
      assert.equals(vim.log.levels.WARN, said.level)
    end)

    it("answers _java.reloadBundles.command with the bundle list", function()
      local handler = vim.lsp.commands["_java.reloadBundles.command"]
      -- The server sends this via workspace/executeClientCommand and waits for a
      -- response; returning the list acknowledges it without an error.
      assert.equals("function", type(handler))
      assert.same(captured.init_options.bundles, handler())
    end)
  end)

  describe("debugger wiring", function()
    it("waits for nvim-dap to load instead of loading it", function()
      if package.loaded["dap"] then
        return H.skip("nvim-dap is already loaded in this process")
      end
      local setup = H.spy(jdtls, "setup_dap")
      open_java(java_project("dap-defer"))
      -- setup_dap's first line is require("dap"): calling it here would load
      -- the whole debugger stack on every first Java file (~150ms).
      assert.is_nil(package.loaded["dap"], "opening a Java file loaded nvim-dap")
      assert.equals(0, setup.count)

      -- What nvim-dap's config fires, synchronously, inside the first
      -- require("dap"). Fired by hand: really loading nvim-dap here would run
      -- mason-nvim-dap's automatic_installation, which downloads adapters.
      vim.api.nvim_exec_autocmds("User", { pattern = "NvimDapLoaded" })
      assert.equals(1, setup.count)
      assert.equals("internalConsole", setup[1][1].config_overrides.console)

      -- Once only.
      vim.api.nvim_exec_autocmds("User", { pattern = "NvimDapLoaded" })
      assert.equals(1, setup.count)
    end)

    it("leaves one pending hook however many Java buffers open first", function()
      if package.loaded["dap"] then
        return H.skip("nvim-dap is already loaded in this process")
      end
      local dir = java_project("dap-many")
      H.write(dir .. "/src/main/java/com/example/Two.java", { "package com.example;", "class Two {}" })
      open_java(dir)
      open_java(dir, "Two")
      local hooks = H.autocmds({ group = "jdtls_setup_dap", event = "User" })
      assert.equals(1, #hooks)
    end)
  end)

  describe("on_attach", function()
    local bufnr, client

    before_each(function()
      bufnr = select(1, open_java(java_project("attach")))
      assert.is_not_nil(captured)
      local srv = fake_lsp.start({
        name = "jdtls",
        bufnr = bufnr,
        root_dir = H.tmpdir("attach-root"),
        capabilities = fake_lsp.caps.full,
      })
      H.track_client(srv.id)
      client = srv.client
      captured.on_attach(client, bufnr)
    end)

    it("maps the Java-specific refactorings buffer-locally", function()
      for _, m in ipairs({
        { "<F9>", "Organize imports" },
        { "<F10>", "Run nearest test" },
        { "<F11>", "Run all tests in class" },
        { "<M-O>", "Organize imports" },
        { "<C-S-v>", "Extract variable" },
        { "<C-S-c>", "Extract constant" },
      }) do
        local map = H.keymap("n", m[1], bufnr)
        assert.is_not_nil(map, "no mapping for " .. m[1])
        assert.equals(m[2], map.desc)
        -- Buffer-local: these must not leak into non-Java buffers, where <F10>
        -- and <C-S-v> mean something else entirely.
        assert.equals(1, map.buffer)
      end
    end)

    it("maps the debug keys that F9-F11 displaced", function()
      for _, lhs in ipairs({ "<leader>db", "<leader>dB", "<leader>dt", "<leader>du", "<leader>dr", "<leader>dR" }) do
        assert.is_not_nil(H.keymap("n", lhs, bufnr), "no mapping for " .. lhs)
      end
    end)

    it("replaces this buffer's autocmds on re-attach", function()
      local before = H.count_autocmds("BufWritePost", "java_ftplugin", bufnr)
      assert.is_true(before > 0)

      -- FileType java re-fires on :e, :e!, :JdtRestart and JdtlsClean's own
      -- `doautocmd FileType`. Stacking instead of replacing added another full
      -- codeLens sweep per event (a references + implementations search over the
      -- whole file) — typing lag that got worse the longer the session ran.
      captured.on_attach(client, bufnr)
      assert.equals(before, H.count_autocmds("BufWritePost", "java_ftplugin", bufnr))
    end)

    it("uses one shared augroup, and clears only the re-attaching buffer", function()
      -- The group is shared across buffers because a name built from bufnr is
      -- never reclaimed (nvim deletes a wiped buffer's autocmds, not its group),
      -- so it leaked one empty augroup per Java file opened. The risk that
      -- introduces is the opposite one: clearing the whole group on attach would
      -- silently delete every other Java buffer's code-lens autocmds.
      local other = H.scratch({ lines = { "x" } })
      local srv = fake_lsp.start({
        name = "jdtls",
        bufnr = other,
        root_dir = H.tmpdir("shared-group-root"),
        capabilities = { codeLensProvider = true },
      })
      H.track_client(srv.id)
      captured.on_attach(srv.client, other)

      -- Re-attaching `other` must leave `bufnr` alone.
      captured.on_attach(srv.client, other)
      assert.is_true(H.count_autocmds("BufWritePost", "java_ftplugin", bufnr) > 0)
      assert.equals(1, H.count_autocmds("BufWritePost", "java_ftplugin", other))

      -- And no per-buffer group name exists to be left behind. Note this cannot
      -- be checked with H.autocmds: nvim has no API that lists augroups, and
      -- nvim_get_autocmds only returns groups that still HAVE autocmds — an empty
      -- group is invisible to it, which is precisely why the leak was silent.
      -- Asking for a group by name errors iff the group does not exist.
      assert.is_false(pcall(vim.api.nvim_get_autocmds, { group = "java_ftplugin_" .. bufnr }))
    end)

    it("does not format on save itself — conform owns that", function()
      -- There used to be a BufWritePre hook here calling vim.lsp.buf.format on
      -- this client. conform.nvim (plugins/editor.lua) already formats every
      -- written buffer, and Java has no CLI formatter entry, so its
      -- lsp_format = "fallback" sends textDocument/formatting to this same
      -- client: the identical request. Both together measured THREE formatting
      -- round trips for a single :write of one Java file, and the one removed
      -- was the unsafe half — vim.lsp.buf.format's synchronous path applies the
      -- server's edits with no changedtick check, where conform drops a result
      -- a later keystroke has invalidated.
      assert.equals(0, H.count_autocmds("BufWritePre", "java_ftplugin", bufnr))
      local formats = H.spy(vim.lsp.buf, "format")
      vim.api.nvim_exec_autocmds("BufWritePre", { buffer = bufnr })
      assert.equals(0, formats.count)
    end)

    it("only sets up the codelens renderer when the server offers lenses", function()
      -- A server without codeLensProvider would otherwise get a CursorMoved
      -- handler doing extmark work on every keystroke for lenses that never come.
      local other = H.scratch({ lines = { "x" } })
      local srv = fake_lsp.start({
        name = "jdtls",
        bufnr = other,
        root_dir = H.tmpdir("nolens-root"),
        capabilities = { hoverProvider = true },
      })
      H.track_client(srv.id)
      captured.on_attach(srv.client, other)

      assert.equals(0, H.count_autocmds("CursorMoved", "java_ftplugin", other))
      assert.is_true(H.count_autocmds("CursorMoved", "java_ftplugin", bufnr) > 0)
    end)

    it("shares one codelens namespace across buffers", function()
      -- Namespaces are process-global and nvim has NO API to delete one, so a
      -- name built from bufnr leaked a permanent entry per Java file opened —
      -- for the whole session, surviving buffer wipe and collectgarbage.
      local names = vim.api.nvim_get_namespaces()
      assert.is_not_nil(names["java_codelens"])
      for name in pairs(names) do
        assert.is_nil(
          name:match("^java_codelens_%d+$"),
          "per-buffer codelens namespace leaked: " .. name
        )
      end
    end)
  end)

  describe("JdtlsClean", function()
    local bufnr

    before_each(function()
      bufnr = select(1, open_java(java_project("clean")))
    end)

    it("registers the command buffer-locally, like its mapping", function()
      -- Buffer-local, NOT global. This file is re-sourced per java buffer and
      -- `workspace_dir` is a per-project local, so a global command was
      -- silently rebound on every java buffer opened and the one surviving
      -- closure belonged to whichever project was sourced LAST. With two
      -- projects open, :JdtlsClean from project A deleted project B's workspace
      -- and left A's stale one exactly as it was — reporting success and fixing
      -- nothing, while B had to re-import from scratch.
      assert.is_not_nil(vim.api.nvim_buf_get_commands(bufnr, {})["JdtlsClean"])
      assert.is_nil(vim.api.nvim_get_commands({})["JdtlsClean"])
      local map = H.keymap("n", "<leader>jc", bufnr)
      assert.is_not_nil(map)
      assert.equals(1, map.buffer)
    end)

    it("wipes the workspace of the project the command was run from", function()
      -- Two projects open at once, which is the case that exposed the global
      -- command: the second buffer's sourcing used to overwrite the first's
      -- closure, so running it from the FIRST buffer wiped the second's
      -- workspace.
      local first_workspace = captured.cmd[#captured.cmd]
      local second = select(1, open_java(java_project("clean-two")))
      local second_workspace = captured.cmd[#captured.cmd]
      assert.not_equals(first_workspace, second_workspace)

      H.write(first_workspace .. "/.metadata/marker", { "stale" })
      H.write(second_workspace .. "/.metadata/marker", { "stale" })
      H.stub(vim.lsp, "get_clients", function() return {} end)

      -- Back to the first buffer and clean from there.
      vim.api.nvim_set_current_buf(bufnr)
      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(200)
      end)

      assert.equals(0, vim.fn.filereadable(first_workspace .. "/.metadata/marker"))
      assert.equals(1, vim.fn.filereadable(second_workspace .. "/.metadata/marker"),
        "cleaned the other project's workspace")
      assert.is_true(vim.api.nvim_buf_is_valid(second))
    end)

    it("wipes the workspace directory it was given", function()
      local workspace = captured.cmd[#captured.cmd]
      assert.equals(1, vim.fn.isdirectory(workspace))
      H.write(workspace .. "/.metadata/marker", { "stale" })

      -- Force the no-clients path. Asserting on "no jdtls is running" would be
      -- a lie in a suite that starts fake clients named jdtls, and the
      -- with-clients path waits on LspDetach (or an 8s fail-safe), which is the
      -- next test's subject.
      H.stub(vim.lsp, "get_clients", function() return {} end)

      local real_delete = vim.fn.delete
      local deletes = H.spy(vim.fn, "delete", function(...) return real_delete(...) end)
      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(200)
      end)

      assert.same({ workspace, "rf" }, deletes[1])
      -- The directory itself is back: the command schedules a
      -- `doautocmd FileType`, which re-runs this ftplugin and re-creates the
      -- workspace before jdtls starts. What must be gone is its CONTENTS — a
      -- stale .metadata is exactly what makes Lombok/dependency changes fail to
      -- take effect.
      assert.equals(0, vim.fn.filereadable(workspace .. "/.metadata/marker"))
    end)

    it("restarts on a modified buffer without losing the unsaved edit", function()
      -- This used to restart with a bare `:edit`, which aborts with E37 "No
      -- write since last change" on a modified buffer — and modified is the
      -- common case, because you reach for :JdtlsClean precisely when
      -- completion has gone dead mid-edit. So the wipe happened, the restart
      -- did not, and the project came back with no server at all until the file
      -- was saved and reopened by hand. `doautocmd FileType` re-sources the
      -- ftplugin and leaves the unsaved lines untouched.
      local workspace = captured.cmd[#captured.cmd]
      vim.api.nvim_buf_set_lines(bufnr, 0, 1, false, { "package com.example; // unsaved" })
      assert.is_true(vim.bo[bufnr].modified)
      H.stub(vim.lsp, "get_clients", function() return {} end)

      local started = 0
      H.spy(jdtls, "start_or_attach", function(config)
        captured = config
        started = started + 1
      end)
      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(300)
      end)

      -- The restart really happened, i.e. the ftplugin was re-sourced…
      assert.is_true(started > 0, "the ftplugin was never re-sourced")
      assert.equals(1, vim.fn.isdirectory(workspace))
      -- …and the edit that was in flight is still there, unwritten.
      assert.is_true(vim.bo[bufnr].modified)
      assert.equals("package com.example; // unsaved",
        vim.api.nvim_buf_get_lines(bufnr, 0, 1, false)[1])
    end)

    it("waits for the server to detach before wiping", function()
      local workspace = captured.cmd[#captured.cmd]
      local srv = fake_lsp.start({
        name = "jdtls",
        bufnr = bufnr,
        -- This project's root, not an arbitrary tmpdir: the command now filters
        -- clients by root_dir, so a client rooted elsewhere is correctly
        -- ignored and the spec would exercise the no-clients path instead.
        root_dir = captured.root_dir,
        capabilities = fake_lsp.caps.full,
      })
      H.track_client(srv.id)
      H.spy(vim.cmd, "edit")

      -- The client's own :stop, not vim.lsp.stop_client: that free function is
      -- deprecated since 0.11 and gone in 0.13, so JdtlsClean force-stops each
      -- client object it already has. Spying on the instance (rather than on
      -- vim.lsp.Client) keeps the stub to this one fake, and not calling
      -- through is the point — the client stays attached, so the assertions
      -- below observe a wipe that correctly has NOT happened yet.
      local stopped = H.spy(srv.client, "stop")
      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(100)
      end)

      -- Deleting a live Eclipse workspace underneath a running JDT LS leaves the
      -- server writing into a deleted .metadata and the restart inherits a
      -- half-built index, so the wipe must not happen until it is gone.
      assert.equals(1, stopped.count)
      assert.equals(1, vim.fn.isdirectory(workspace))
    end)

    it("stops only this project's clients, not every jdtls in the session", function()
      -- One Neovim session routinely holds several jdtls clients, one per
      -- multi-module project. The unfiltered get_clients({ name = "jdtls" })
      -- force-stopped all of them, so cleaning one project's workspace killed
      -- completion in every other Java project open — each then paying a full
      -- Gradle/Maven re-import to come back.
      local mine = fake_lsp.start({
        name = "jdtls",
        bufnr = bufnr,
        root_dir = captured.root_dir,
        capabilities = fake_lsp.caps.full,
      })
      H.track_client(mine.id)
      local other_buf = H.scratch({ lines = { "x" } })
      local other = fake_lsp.start({
        name = "jdtls",
        bufnr = other_buf,
        root_dir = H.tmpdir("other-project"),
        capabilities = fake_lsp.caps.full,
      })
      H.track_client(other.id)
      vim.api.nvim_set_current_buf(bufnr)

      local mine_stopped = H.spy(mine.client, "stop")
      local other_stopped = H.spy(other.client, "stop")
      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(100)
      end)

      assert.equals(1, mine_stopped.count)
      assert.equals(0, other_stopped.count)
    end)

    it("stops the project's spring-boot server even when its root is an ancestor", function()
      -- boot-ls roots at { .git, mvnw, gradlew }; this ftplugin also stops at
      -- settings.gradle, so in a build whose settings.gradle sits below its .git
      -- the two roots differ. An equality filter never matched the boot-ls
      -- client there, and the JVM :JdtlsClean exists to reclaim survived it.
      local root = captured.root_dir
      local function fake(name, dir)
        local s = fake_lsp.start({ name = name, bufnr = bufnr, root_dir = dir, capabilities = fake_lsp.caps.full })
        H.track_client(s.id)
        return H.spy(s.client, "stop")
      end
      local boot_above = fake("spring-boot", vim.fs.dirname(root))
      local boot_elsewhere = fake("spring-boot", H.tmpdir("unrelated"))
      -- jdtls keeps exact equality: one rooted in a nested build is a different
      -- project, whose import must survive.
      local nested_jdtls = fake("jdtls", root .. "/nested")

      H.capture_notifications(function()
        vim.cmd("JdtlsClean")
        vim.wait(100)
      end)

      assert.equals(1, boot_above.count)
      assert.equals(0, boot_elsewhere.count)
      assert.equals(0, nested_jdtls.count)
    end)
  end)
end)
