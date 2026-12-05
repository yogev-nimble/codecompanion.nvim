local h = require("tests.helpers")
local adapter

local new_set = MiniTest.new_set
T = new_set()

T["WebRouter adapter"] = new_set({
  hooks = {
    pre_case = function()
      adapter = require("codecompanion.adapters").resolve("webrouter")
    end,
  },
})

T["WebRouter adapter"]["searches FREE backends by default"] = function()
  adapter.methods.tools.web_search.setup(adapter, {}, { query = "neovim", domains = {} })

  h.eq({ "--max-results=5", "--max-cost=0", "--", "neovim" }, adapter.env.args)
end

T["WebRouter adapter"]["limits the search to the requested domains"] = function()
  adapter.methods.tools.web_search.setup(adapter, { time_range = "week" }, {
    query = "-v release notes",
    domains = { "neovim.io", "github.com" },
  })

  h.eq({
    "--max-results=5",
    "--max-cost=0",
    "--recency=week",
    "--include-domain=neovim.io",
    "--include-domain=github.com",
    "--",
    "-v release notes",
  }, adapter.env.args)
end

T["WebRouter adapter"]["returns each result as an attachment"] = function()
  local output = adapter.methods.tools.web_search.callback(adapter, {
    body = vim.json.encode({
      results = {
        { url = "https://neovim.io/news", title = "News", description = "Short", content = "Full page text" },
        { url = "https://neovim.io/doc", title = "Docs", description = "Only a description" },
      },
    }),
  })

  h.eq({
    status = "success",
    content = {
      { url = "https://neovim.io/news", title = "News", content = "Full page text" },
      { url = "https://neovim.io/doc", title = "Docs", content = "Only a description" },
    },
  }, output)
end

T["WebRouter adapter"]["reports a failed search back to the tool"] = function()
  local original_system = vim.system
  vim.system = function(_, _, on_exit)
    on_exit({ code = 1, stderr = '{"error": {"type": "ProviderError"}}' })
    return {}
  end

  local response
  adapter.methods.tools.web_search.setup(adapter, {}, { query = "neovim", domains = {} })
  local function run_now(fn)
    fn()
  end
  local client = { adapter = adapter, methods = { schedule = run_now } }
  adapter.opts.request(client, {}, {
    callback = function(_, data)
      response = adapter.methods.tools.web_search.callback(adapter, data)
    end,
  })
  vim.system = original_system

  h.eq("error", response.status)
  h.expect_contains("ProviderError", response.content)
end

return T
