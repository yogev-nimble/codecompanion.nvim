local log = require("codecompanion.utils.log")

local fmt = string.format

---@class CodeCompanion.HTTPAdapter
return {
  name = "webrouter",
  formatted_name = "WebRouter",
  opts = {
    stream = false,
    timeout = 60000, -- Timeout for the search (milliseconds)
    ---Override the default HTTP request with a CLI-based one
    ---@param self CodeCompanion.HTTPClient
    ---@param _payload table
    ---@param actions { callback: fun(err: nil|table, data: nil|table) }
    ---@param _opts? table
    ---@return vim.SystemObj|nil
    request = function(self, _payload, actions, _opts)
      local timeout = self.adapter.opts.timeout

      local function fail(message)
        log:error("[WebRouter Adapter] %s", message)
        actions.callback(nil, { error = message })
      end

      local cmd = vim.list_extend({ "webrouter", "search" }, self.adapter.env.args)
      local ok, job = pcall(vim.system, cmd, { text = true, timeout = timeout }, function(result)
        self.methods.schedule(function()
          if result.code == 124 then
            return fail(fmt("`webrouter` timed out after %dms", timeout))
          end
          if result.code ~= 0 then
            return fail(fmt("`webrouter` failed (exit %d): %s", result.code, result.stderr or ""))
          end
          actions.callback(nil, { body = result.stdout })
        end)
      end)

      if not ok then
        return fail(fmt("Failed to run `webrouter`: %s", job))
      end

      return job
    end,
  },
  env = {},
  schema = {
    model = {
      default = "webrouter",
    },
  },
  methods = {
    tools = {
      web_search = {
        ---@param self CodeCompanion.HTTPAdapter
        ---@param opts? { max_results?: number, time_range?: string, max_cost?: number }
        ---@param data { query: string, domains?: string[] }
        setup = function(self, opts, data)
          opts = opts or {}

          local args = {
            "--max-results=" .. tostring(opts.max_results or 5),
            "--max-cost=" .. tostring(opts.max_cost or 0), -- 0 keeps the search on free, keyless backends
          }
          if opts.time_range then
            table.insert(args, "--recency=" .. opts.time_range)
          end
          for _, domain in ipairs(data.domains or {}) do
            table.insert(args, "--include-domain=" .. domain)
          end
          vim.list_extend(args, { "--", data.query })

          self.env = vim.tbl_deep_extend("force", self.env, { args = args })
        end,

        ---Process the output from the web search tool
        ---@param self CodeCompanion.HTTPAdapter
        ---@param data { body?: string, error?: string }
        ---@return table{status: string, content: string}|nil
        callback = function(self, data)
          if data.error then
            return { status = "error", content = data.error }
          end

          local ok, body = pcall(vim.json.decode, data.body)
          if not ok then
            log:error("[WebRouter Adapter] Error decoding JSON: %s", data.body)
            return { status = "error", content = "Could not parse JSON response" }
          end

          if body.results == nil or #body.results == 0 then
            return { status = "error", content = "No results found" }
          end

          local output = vim
            .iter(body.results)
            :map(function(result)
              return {
                content = result.content or result.description or "",
                title = result.title or "",
                url = result.url or "",
              }
            end)
            :totable()

          return { status = "success", content = output }
        end,
      },
    },
  },
}
