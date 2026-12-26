local helpers = require("tests.chezmoi.helpers")
local status = require("chezmoi_status")

describe("chezmoi status", function()
  local home

  before_each(function()
    home = helpers.new_home()
  end)

  after_each(function()
    home.close()
  end)

  it("marks folders and files", function()
    helpers.write(home.source .. "/dot_new/file", "text")

    local folders = {}
    for _, item in ipairs(status.items()) do
      if item.status then
        folders[item.text] = item.folder
      end
    end

    assert.same({ [".new"] = true, [".new/file"] = false }, folders)
  end)

  it("returns nil when chezmoi fails", function()
    helpers.write(home.source .. "/dot_bad.tmpl", "{{ broken")

    assert.is_nil(status.items())
    assert.is_true(home.said("chezmoi status failed"))
  end)

  it("does not claim an ignored file was added", function()
    helpers.write(home.source .. "/.chezmoiignore", ".ignored")
    helpers.write(home.path .. "/.ignored", "text")

    status.operations.add(home.item(".ignored"))

    assert.is_true(home.said("ignoring"))
    assert.is_false(home.said("chezmoi add: .ignored"))
  end)

  for _, prefix in ipairs({ "create_", "modify_" }) do
    it("refuses to add over a " .. prefix .. " file", function()
      local source = home.source .. "/" .. prefix .. "dot_special"
      helpers.write(source, "original")
      helpers.write(home.path .. "/.special", "home")

      status.operations.add(home.item(".special"))

      assert.equal("original", helpers.read(source))
      assert.is_true(home.said("special " .. prefix))
    end)
  end

  it("refuses to re-add a template", function()
    helpers.write(home.source .. "/dot_templated.tmpl", "original")
    helpers.write(home.path .. "/.templated", "home")

    status.operations.re_add(home.item(".templated"))

    assert.is_true(home.said("does not re-add templates"))
  end)

  it("refuses to re-add a link", function()
    helpers.write(home.source .. "/symlink_dot_link", "target")
    helpers.write(home.path .. "/.link", "home")

    status.operations.re_add(home.item(".link"))

    assert.is_true(home.said("does not re-add links"))
  end)

  it("refuses to re-add a file set for deletion, but adds it", function()
    helpers.write(home.source .. "/remove_dot_file", "")
    helpers.write(home.path .. "/.file", "home")

    status.operations.re_add(home.item(".file"))
    assert.is_true(home.said("set to delete it"))

    status.operations.add(home.item(".file"))
    assert.equal("home", helpers.read(home.source .. "/dot_file"))
  end)

  it("re-adds the home file into chezmoi", function()
    home.track(".file", "old")
    helpers.write(home.path .. "/.file", "new")

    status.operations.re_add(home.item(".file"))

    assert.equal("new", helpers.read(home.source .. "/dot_file"))
  end)

  it("keeps the file when forget is declined", function()
    home.track(".file", "text")
    home.answer = 2

    status.operations.forget(home.item(".file"))

    assert.equal(1, home.questions)
    assert.equal("text", helpers.read(home.source .. "/dot_file"))
  end)

  it("keeps the home file when apply is declined", function()
    home.track(".file", "old")
    helpers.write(home.path .. "/.file", "new")
    home.answer = 2

    status.operations.apply(home.item(".file"))

    assert.equal(1, home.questions)
    assert.equal("new", helpers.read(home.path .. "/.file"))
  end)

  it("creates missing parent folders on apply", function()
    helpers.write(home.source .. "/dot_new/sub/file", "text")

    status.operations.apply(home.item(".new/sub/file"))

    assert.equal("text", helpers.read(home.path .. "/.new/sub/file"))
  end)

  it("says so when the file already matches", function()
    home.track(".file", "text")

    status.operations.apply(home.item(".file"))

    assert.equal(0, home.questions)
    assert.is_true(home.said("already matches"))
  end)

  it("applies a saved chezmoi file", function()
    home.track(".file", "old")
    helpers.write(home.source .. "/dot_file", "new")

    status.apply_on_save(home.source, home.source .. "/dot_file")

    assert.equal("new", helpers.read(home.path .. "/.file"))
  end)

  it("does not replace a home file chezmoi has never written", function()
    helpers.write(home.path .. "/.file", "mine")
    helpers.write(home.source .. "/dot_file", "theirs")

    status.apply_on_save(home.source, home.source .. "/dot_file")

    assert.equal("mine", helpers.read(home.path .. "/.file"))
    assert.is_true(home.said("chezmoi has never written"))
  end)

  it("does not run a saved script", function()
    local script = home.source .. "/run_script.sh"
    helpers.write(script, '#!/bin/sh\ntouch "$HOME/ran"')

    status.apply_on_save(home.source, script)

    assert.is_nil(helpers.read(home.path .. "/ran"))
    assert.is_true(home.said("Saved, not applied: run_script.sh"))
  end)
end)
