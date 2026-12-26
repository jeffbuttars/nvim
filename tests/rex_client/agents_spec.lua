local agents = require("rex_client.agents")
local sidebar = require("rex_client.sidebar")

local count = 0

local function record(state, extra)
  count = count + 1
  return vim.tbl_extend("keep", extra or {}, {
    state = state,
    effective_app = "claude-code",
    updated_at = ("2026-12-26T12:00:%09.6f-07:00"):format(count),
  })
end

local function report(block_id, status, id)
  agents.on_event({
    type = "session_event",
    payload = {
      session_id = "session:1",
      event = {
        type = "block_event",
        payload = {
          block_id = block_id,
          name = "program_status_changed",
          payload = { id = id or "", reason = "report", record = status },
        },
      },
    },
  })
end

local function states()
  return vim.tbl_map(function(agent)
    return agent.state
  end, agents.list())
end

describe("agents", function()
  before_each(agents.reset)

  it("sorts by how much each one needs you", function()
    for index, state in ipairs({ "idle", "working", "done", "error", "blocked" }) do
      report("block:" .. index, record(state))
    end
    assert.are.same({ "blocked", "error", "done", "working", "idle" }, states())
  end)

  it("shows the most urgent of a terminal's statuses", function()
    report("block:1", record("working"))
    report("block:1", record("blocked", { msg = "Approve deploy" }), "deploy/eu")
    report("block:1", record("done"), "deploy/us")
    local list = agents.list()
    assert.are.equal(1, #list)
    assert.are.equal("blocked", list[1].state)
    assert.are.equal("Approve deploy", list[1].message)
  end)

  it("shows a done agent as idle once you visit it, until it finishes again", function()
    report("block:1", record("done"))
    assert.are.same({ "done" }, states())
    agents.visit("block:1")
    assert.are.same({ "idle" }, states())
    report("block:1", record("working"))
    report("block:1", record("done"))
    assert.are.same({ "done" }, states())
  end)

  it("counts an unknown status as idle", function()
    report("block:1", record("meditating"))
    assert.are.same({ "idle" }, states())
  end)

  it("keeps strange characters in a message from breaking the list", function()
    report("block:1", record("blocked", { msg = "one\ntwo\27[31m" .. ("wide 漢字 "):rep(20) }))
    local lines = sidebar.lines(agents.list(), 30)
    for _, line in ipairs(lines) do
      assert.is_nil(line.text:find("%c"))
      assert.is_true(vim.fn.strdisplaywidth(line.text) <= 30, line.text)
    end
  end)
end)
