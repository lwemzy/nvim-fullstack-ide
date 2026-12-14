-- spring-javaformat on a buffer, through stdin/stdout.
--
-- The project's own engine (io.spring.javaformat's shaded Eclipse formatter plus
-- its Spring-specific passes), not a jdtls profile — jdtls cannot load it — and
-- not the project's `./gradlew format` task either. That task was the first
-- attempt and is unusable from an editor: it rewrites the whole source set on
-- disk rather than the buffer handed to it, only runs where nvim's cwd holds
-- `gradlew`, does nothing at all for a Maven project, and through conform's
-- temp-file path it formatted a stray `.conform.*.java` copy inside src/.
--
-- So the formatter jar itself, driven by a 10-line class compiled once
-- (SpringJavaFormat.java, beside this file's data dir): stdin in, stdout out,
-- the project's .springjavaformatconfig honoured. ~0.25s per run on a warm
-- disk, and it runs from format_after_save, so it never holds up a write.
--
-- Where the jar comes from, in order: Maven's local repository, Gradle's
-- module cache (either is there already for a project that builds with the
-- plugin), else a one-time download from Maven Central into stdpath("data"),
-- checked against Central's published sha256. The download is asynchronous and
-- starts on first need; the saves before it lands format nothing rather than
-- falling back to jdtls's default style, which is the wrong style here.

local M = {}

--- The version used when the build names the plugin without a number this can
--- read (a property it cannot resolve, or only a .springjavaformatconfig).
--- Patch releases of the engine format near-identically; the project's
--- `./gradlew checkFormat` stays the authority either way.
M.DEFAULT_VERSION = "0.0.48"

local ARTIFACT = "spring-javaformat-formatter-shaded"
local CENTRAL = "https://repo1.maven.org/maven2/io/spring/javaformat/" .. ARTIFACT

--- The JDK floor for the helper class. The jar itself targets Java 8; 17 is
--- what the class is compiled for, and any JDK this config can find for jdtls
--- (21+) clears it.
local MIN_JAVA = 17

local HELPER = [[
import io.spring.javaformat.config.JavaFormatConfig;
import io.spring.javaformat.formatter.StreamsFormatter;
import java.io.File;
import java.nio.charset.StandardCharsets;

public class SpringJavaFormat {
  public static void main(String[] args) throws Exception {
    JavaFormatConfig config = JavaFormatConfig.findFrom(new File(args[0]));
    new StreamsFormatter(config)
        .format(System.in, StandardCharsets.UTF_8)
        .writeTo(System.out, StandardCharsets.UTF_8);
  }
}
]]

local function home() return vim.fn.stdpath("data") .. "/spring-javaformat" end

local function jar_name(version) return ("%s-%s.jar"):format(ARTIFACT, version) end

--- An existing copy of the jar, or nil. Maven and Gradle caches first: a
--- project that builds with the plugin has usually fetched it already.
function M.jar(version)
  local name = jar_name(version)
  local candidates = {
    home() .. "/" .. version .. "/" .. name,
    vim.fs.normalize("~/.m2/repository/io/spring/javaformat/" .. ARTIFACT .. "/" .. version .. "/" .. name),
  }
  vim.list_extend(candidates, vim.fn.glob(vim.fs.normalize(
    "~/.gradle/caches/modules-2/files-2.1/io.spring.javaformat/" .. ARTIFACT .. "/" .. version .. "/*/" .. name
  ), true, true))
  for _, path in ipairs(candidates) do
    if vim.fn.filereadable(path) == 1 then return path end
  end
end

--- The JDK to compile and run the helper with: { java, javac } or nil.
local function toolchain()
  local jdk = require("config.java.jdk").server_jdk(MIN_JAVA)
  if not jdk then return nil end
  local java, javac = jdk.path .. "/bin/java", jdk.path .. "/bin/javac"
  if vim.fn.executable(java) == 0 or vim.fn.executable(javac) == 0 then return nil end
  return { java = java, javac = javac }
end

local function helper_dir() return home() .. "/helper" end

local function helper_ready()
  return vim.fn.filereadable(helper_dir() .. "/SpringJavaFormat.class") == 1
end

local function sha256_cmd(path)
  if vim.fn.executable("sha256sum") == 1 then return { "sha256sum", path } end
  return { "shasum", "-a", "256", path }
end

local pending = {}

local function notify(msg, level)
  vim.schedule(function() vim.notify("spring-javaformat: " .. msg, level or vim.log.levels.INFO) end)
end

--- Fetch the jar if no cache has it, then compile the helper against it.
--- Asynchronous; `pending` makes a burst of saves start it once.
function M.ensure(version)
  if pending[version] then return end
  local tools = toolchain()
  if not tools then
    pending[version] = true
    notify(("no JDK %d+ found — Java files in this project will not be formatted"):format(MIN_JAVA), vim.log.levels.WARN)
    return
  end
  pending[version] = true

  local function compile(jar)
    if helper_ready() then
      pending[version] = nil
      return
    end
    vim.fn.mkdir(helper_dir(), "p")
    local src = helper_dir() .. "/SpringJavaFormat.java"
    vim.fn.writefile(vim.split(HELPER, "\n"), src)
    vim.system({ tools.javac, "--release", tostring(MIN_JAVA), "-cp", jar, "-d", helper_dir(), src }, {}, function(res)
      pending[version] = nil
      if res.code ~= 0 then
        notify("compiling the formatter helper failed:\n" .. (res.stderr or ""), vim.log.levels.ERROR)
      else
        notify("ready — Java files format on the next save")
      end
    end)
  end

  local existing = M.jar(version)
  if existing then return compile(existing) end

  if vim.fn.executable("curl") == 0 then
    notify("curl is not installed, so " .. jar_name(version) .. " cannot be fetched", vim.log.levels.WARN)
    return
  end
  local dir = home() .. "/" .. version
  vim.fn.mkdir(dir, "p")
  local final = dir .. "/" .. jar_name(version)
  local partial = final .. ".part"
  local url = ("%s/%s/%s"):format(CENTRAL, version, jar_name(version))
  notify("fetching " .. jar_name(version) .. " from Maven Central…")

  local function fail(msg)
    vim.fn.delete(partial)
    notify(msg, vim.log.levels.ERROR)
    -- Left set on purpose: retrying a failed download on every save of every
    -- Java file is worse than one message. A restart retries.
  end

  vim.system({ "curl", "-fsSL", "-m", "120", "-o", partial, url }, {}, function(dl)
    if dl.code ~= 0 then return fail("download failed: " .. (dl.stderr or url)) end
    vim.system({ "curl", "-fsSL", "-m", "30", url .. ".sha256" }, { text = true }, function(sum)
      local want = sum.code == 0 and (sum.stdout or ""):match("%x+")
      if not want or #want ~= 64 then return fail("could not fetch the jar's sha256 from Maven Central") end
      vim.system(sha256_cmd(partial), { text = true }, function(got)
        local have = got.code == 0 and (got.stdout or ""):match("^%x+")
        if have ~= want then return fail("checksum mismatch for " .. jar_name(version) .. "; discarded") end
        vim.schedule(function()
          vim.uv.fs_rename(partial, final)
          compile(final)
        end)
      end)
    end)
  end)
end

--- Can `bufnr` be formatted right now? Starts the fetch/compile when not, so
--- the first save in a project is what sets it up.
function M.available(bufnr)
  local info = require("config.java.project").spring_javaformat(bufnr)
  if not info then return false end
  local version = info.version or M.DEFAULT_VERSION
  if M.jar(version) and helper_ready() and toolchain() then return true end
  M.ensure(version)
  return false
end

--- conform's formatter definition. `condition` is what keeps an unready
--- formatter from running; lua/plugins/editor.lua turns the LSP fallback off
--- for these projects, so "unready" means "unformatted", never jdtls's style.
function M.formatter()
  return {
    stdin = true,
    command = function()
      local tools = toolchain()
      return tools and tools.java or "java"
    end,
    args = function(_, ctx)
      local info = require("config.java.project").spring_javaformat(ctx.buf)
      local jar = M.jar((info and info.version) or M.DEFAULT_VERSION)
      -- The file's own path: JavaFormatConfig.findFrom walks up from it to the
      -- nearest .springjavaformatconfig (indentation style, Java baseline).
      return { "-XX:TieredStopAtLevel=1", "-Xshare:auto", "-cp", helper_dir() .. ":" .. jar, "SpringJavaFormat", ctx.filename }
    end,
    condition = function(_, ctx) return M.available(ctx.buf) end,
  }
end

return M
