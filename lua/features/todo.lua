local state = {
  floating = {
    buf = -1,
    win = -1,
  },
  help_win = -1,
  aerial_win = -1,
}

local AERIAL_WIDTH = 35

local todo_file = vim.fn.stdpath("state") .. "/todo.md"
local lock_file = vim.fn.stdpath("state") .. "/todo.lock"
local folds_file = vim.fn.stdpath("state") .. "/todo_folds.json"
local backup_dir = vim.fn.stdpath("state") .. "/todo_backups/"
local snapshot_dir = backup_dir .. "snapshots/"
local load_todo_file  -- forward declaration
local backup_file = backup_dir .. "todo_" .. os.date("%Y-%m-%d") .. ".md"

local function backup_todo()
  if vim.fn.filereadable(todo_file) == 0 then return end
  vim.fn.mkdir(backup_dir, "p")
  if vim.fn.filereadable(backup_file) == 1 then return end
  vim.fn.system({ "cp", todo_file, backup_file })
  local files = vim.fn.glob(backup_dir .. "todo_[0-9][0-9][0-9][0-9]-*.md", false, true)
  table.sort(files)
  for i = 1, #files - 30 do
    vim.fn.delete(files[i])
  end
end

local function restore_todo()
  local backups = {}
  local function add(glob, pattern, kind)
    for _, file in ipairs(vim.fn.glob(glob, false, true)) do
      local stamp = file:match(pattern)
      table.insert(backups, { file = file, stamp = stamp, label = kind and (kind .. " " .. stamp) or stamp })
    end
  end
  add(backup_dir .. "todo_[0-9][0-9][0-9][0-9]-*.md", "todo_(%d%d%d%d%-%d%d%-%d%d)%.md$")
  add(backup_dir .. "todo_pre-restore_*.md", "todo_pre%-restore_([%dT%-]+)%.md$", "pre-restore")
  add(snapshot_dir .. "todo_*.md", "todo_([%dT%-]+)%.md$", "snapshot")
  if #backups == 0 then
    vim.notify("No todo backups found", vim.log.levels.WARN)
    return
  end
  table.sort(backups, function(a, b) return a.stamp > b.stamp end)
  local files = vim.tbl_map(function(b) return b.file end, backups)
  local labels = vim.tbl_map(function(b) return b.label end, backups)
  vim.ui.select(labels, { prompt = "Restore todo from backup:" }, function(choice, idx)
    if not choice then return end
    -- delete old pre-restore backups (except the one being restored)
    for _, f in ipairs(vim.fn.glob(backup_dir .. "todo_pre-restore_*.md", false, true)) do
      if f ~= files[idx] then vim.fn.delete(f) end
    end
    local pre_restore = backup_dir .. "todo_pre-restore_" .. os.date("%Y-%m-%dT%H%M%S") .. ".md"
    if vim.fn.filereadable(todo_file) == 1 then
      vim.fn.system({ "cp", todo_file, pre_restore })
    end
    vim.fn.system({ "cp", files[idx], todo_file })
    if files[idx]:find("pre%-restore") then vim.fn.delete(files[idx]) end
    vim.notify("Restored todo from " .. choice, vim.log.levels.INFO)
    local buf = state.floating.buf
    if buf and vim.api.nvim_buf_is_valid(buf) then
      load_todo_file(buf)
    end
  end)
end

local function pid_alive(pid)
  vim.fn.system("kill -0 " .. pid .. " 2>/dev/null")
  return vim.v.shell_error == 0
end

local function acquire_lock()
  if vim.fn.filereadable(lock_file) == 1 then
    local pid = tonumber(vim.fn.readfile(lock_file)[1])
    if pid and pid_alive(pid) then
      return false
    end
    -- Stale lock — process is gone, clean it up
  end
  vim.fn.writefile({ tostring(vim.fn.getpid()) }, lock_file)
  return true
end

local function release_lock()
  if vim.fn.filereadable(lock_file) == 1 then
    local pid = tonumber(vim.fn.readfile(lock_file)[1])
    if pid == vim.fn.getpid() then
      vim.fn.delete(lock_file)
    end
  end
end

local function create_floating_window(opts)
  opts = opts or {}
  local width = opts.width or math.floor(vim.o.columns * 0.8)
  local height = opts.height or math.floor(vim.o.lines * 0.8)
  local col = math.floor((vim.o.columns - width) / 2)
  local row = math.floor((vim.o.lines - height) / 2)

  local buf = state.floating.buf
  if not vim.api.nvim_buf_is_valid(buf) then
    buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_option(buf, "filetype", "markdown")
    vim.api.nvim_buf_set_option(buf, "buflisted", false)
    vim.api.nvim_buf_set_option(buf, "modifiable", true)
  end

  vim.api.nvim_set_hl(0, "TodoBorder", { fg = "#89b4fa", bg = "NONE" })
  vim.api.nvim_set_hl(0, "TodoTitle", { fg = "#a6e3a1", bg = "NONE", bold = true })

  local border = opts.border or { "╭", "─", "╮", "│", "╯", "─", "╰", "│" }
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    col = col,
    row = row,
    style = "minimal",
    border = border,
    title = border ~= "none" and " 📝 Todo List " or nil,
    title_pos = border ~= "none" and "center" or nil,
  })

  vim.api.nvim_win_set_option(win, "winhl", "FloatBorder:TodoBorder,FloatTitle:TodoTitle")
  vim.api.nvim_win_set_option(win, "conceallevel", 2)
  vim.api.nvim_win_set_option(win, "concealcursor", "niv")
  vim.api.nvim_win_set_option(win, "number", true)
  vim.api.nvim_win_set_option(win, "relativenumber", false)
  vim.api.nvim_win_set_option(win, "cursorline", true)
  vim.api.nvim_win_set_option(win, "wrap", true)

  vim.api.nvim_buf_set_option(buf, "shiftwidth", 2)
  vim.api.nvim_buf_set_option(buf, "tabstop", 2)
  vim.api.nvim_buf_set_option(buf, "softtabstop", 2)
  vim.api.nvim_buf_set_option(buf, "expandtab", true)

  return { buf = buf, win = win }
end

load_todo_file = function(buf)
  vim.api.nvim_buf_set_option(buf, "modifiable", true)
  vim.fn.mkdir(vim.fn.stdpath("state"), "p")

  if vim.fn.filereadable(todo_file) == 1 then
    local lines = vim.fn.readfile(todo_file)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  else
    local initial_content = {
      "# 📋 My Todo List",
      "",
      "## 🎯 Today's Tasks",
      "- [ ] Add your important tasks here",
      "- [ ] Use `<space>+Enter` to toggle completion",
      "- [x] ✨ Example completed task",
      "",
      "## 💡 Ideas & Notes",
      "- [ ] Brainstorm new features",
      "- [ ] Review code improvements",
      "",
      "## 📅 This Week",
      "- [ ] Plan upcoming projects",
      "- [ ] Schedule team meetings",
      "",
      "---",
      "*Tip: Use markdown formatting for better organization!*",
    }
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, initial_content)
  end

  vim.api.nvim_buf_set_option(buf, "modified", false)
end

--- Skips an unloaded buffer: nvim unloads it before VimLeavePre when its terminal hangs up.
local function save_todo_file(buf)
  if not vim.api.nvim_buf_is_loaded(buf) then return end
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  vim.fn.writefile(lines, todo_file)
  vim.api.nvim_buf_set_option(buf, "modified", false)
end

local function save_folds(win)
  local closed = vim.api.nvim_win_call(win, function()
    local lnums = {}
    for lnum = 1, vim.fn.line("$") do
      if vim.fn.foldclosed(lnum) == lnum then
        table.insert(lnums, lnum)
        vim.cmd(lnum .. "foldopen")
      end
    end
    return lnums
  end)
  vim.fn.writefile({ vim.json.encode(closed) }, folds_file)
end

local function restore_folds(win)
  if vim.fn.filereadable(folds_file) == 0 then return end
  local closed = vim.json.decode(vim.fn.readfile(folds_file)[1])
  vim.api.nvim_win_call(win, function()
    vim.cmd("normal! zR")
    local last = vim.fn.line("$")
    for i = #closed, 1, -1 do
      if closed[i] <= last then
        pcall(vim.cmd, closed[i] .. "foldclose")
      end
    end
  end)
end

local checkbox = require("features.checkbox")
local toggle_checkbox = checkbox.toggle_checkbox
local toggle_checkbox_range = checkbox.toggle_checkbox_range

local function set_todo_width(width)
  local config = vim.api.nvim_win_get_config(state.floating.win)
  config.width = width
  vim.api.nvim_win_set_config(state.floating.win, config)
end

local function close_aerial()
  if vim.api.nvim_win_is_valid(state.aerial_win) then
    vim.api.nvim_win_close(state.aerial_win, true)
  end
end

--- Split the todo float so aerial takes its right side, keeping the outer footprint.
local function open_aerial()
  local todo_win = state.floating.win
  local config = vim.api.nvim_win_get_config(todo_win)
  local full_width = config.width
  set_todo_width(full_width - AERIAL_WIDTH - 2)

  local aerial_config = {
    relative = "editor",
    width = AERIAL_WIDTH,
    height = config.height,
    row = config.row,
    col = config.col + full_width - AERIAL_WIDTH,
    border = { "╭", "─", "╮", "│", "╯", "─", "╰", "│" },
    title = " Outline ",
    title_pos = "center",
  }
  state.aerial_win = vim.api.nvim_open_win(
    vim.api.nvim_create_buf(false, true),
    true,
    vim.tbl_extend("force", aerial_config, { style = "minimal" })
  )
  vim.api.nvim_win_set_option(state.aerial_win, "winhl", "FloatBorder:TodoBorder,FloatTitle:TodoTitle")
  vim.w[todo_win].aerial_float = aerial_config
  require("aerial").open_in_win(state.aerial_win, todo_win)
  vim.api.nvim_win_set_option(state.aerial_win, "cursorline", true)
  vim.keymap.set("n", "<C-h>", function()
    vim.api.nvim_set_current_win(todo_win)
  end, { buffer = vim.api.nvim_win_get_buf(state.aerial_win), silent = true, desc = "Focus todo" })

  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(state.aerial_win),
    once = true,
    callback = function()
      state.aerial_win = -1
      if vim.api.nvim_win_is_valid(todo_win) then
        vim.w[todo_win].aerial_float = nil
        set_todo_width(full_width)
      end
    end,
  })
end

local function toggle_aerial()
  if vim.api.nvim_win_is_valid(state.aerial_win) then
    close_aerial()
  else
    open_aerial()
  end
end

local function close_todo(buf)
  save_todo_file(buf)
  release_lock()
  close_aerial()
  if vim.api.nvim_win_is_valid(state.help_win) then
    vim.api.nvim_win_close(state.help_win, true)
    state.help_win = -1
  end
  if vim.api.nvim_win_is_valid(state.floating.win) then
    vim.api.nvim_win_hide(state.floating.win)
  end
end

local function setup_todo_keymaps(buf)
  local opts = { buffer = buf, silent = true }

  vim.keymap.set("n", "<C-q>", function()
    close_todo(buf)
  end, vim.tbl_extend("force", opts, { desc = "Close todo window" }))

  vim.keymap.set("n", "<cr>", toggle_checkbox, vim.tbl_extend("force", opts, { desc = "Toggle todo checkbox" }))
  vim.keymap.set(
    "v",
    "<cr>",
    toggle_checkbox_range,
    vim.tbl_extend("force", opts, { desc = "Toggle multiple todo checkboxes" })
  )

  local function go_to_file(split_cmd)
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]

    local start_pos = col
    local end_pos = col

    while start_pos > 0 and line:sub(start_pos, start_pos):match("[%S]") do
      start_pos = start_pos - 1
    end
    start_pos = start_pos + 1

    while end_pos < #line and line:sub(end_pos + 1, end_pos + 1):match("[%S]") do
      end_pos = end_pos + 1
    end

    local filename = line:sub(start_pos, end_pos)

    if filename == "" then
      vim.notify("No file name under cursor", vim.log.levels.WARN)
      return
    end

    local file_part, line_part, col_part = filename:match("^(.+):(%d+):?(%d*)$")
    if not file_part then
      file_part = filename
      line_part = nil
      col_part = nil
    end

    close_todo(buf)
    vim.cmd(split_cmd .. " " .. vim.fn.fnameescape(file_part))

    if line_part then
      local line_num = tonumber(line_part)
      local col_num = col_part and tonumber(col_part) or 1
      vim.api.nvim_win_set_cursor(0, { line_num, col_num - 1 })
    end
  end

  vim.keymap.set("n", "gf", function()
    go_to_file("edit")
  end, vim.tbl_extend("force", opts, { desc = "Close todo and go to file" }))

  vim.keymap.set("n", "gF", function()
    go_to_file("tabedit")
  end, vim.tbl_extend("force", opts, { desc = "Close todo and go to file in new tab" }))

  vim.keymap.set("n", "<leader>a", toggle_aerial, vim.tbl_extend("force", opts, { desc = "Toggle outline" }))
  vim.keymap.set("n", "<C-l>", function()
    if vim.api.nvim_win_is_valid(state.aerial_win) then
      vim.api.nvim_set_current_win(state.aerial_win)
    end
  end, vim.tbl_extend("force", opts, { desc = "Focus outline" }))

  vim.keymap.set("n", "R", restore_todo, vim.tbl_extend("force", opts, { desc = "Restore todo from backup" }))

  vim.keymap.set("n", "?", function()
    if vim.api.nvim_win_is_valid(state.help_win) then
      vim.api.nvim_win_close(state.help_win, true)
      state.help_win = -1
    else
      local help_buf = vim.api.nvim_create_buf(false, true)
      local help_content = {
        "Keymaps:",
        "<Enter> - Toggle checkbox",
        "V + <Enter> - Toggle multiple todos",
        "<Ctrl-q> - Close todo",
        "gf - Close todo and go to file",
        "gF - Close todo and go to file in new tab",
        "R - Restore from backup",
        "<leader>a - Toggle outline",
        "? - Toggle this help",
      }
      vim.api.nvim_buf_set_lines(help_buf, 0, -1, false, help_content)

      local help_width = 38
      local help_height = 9
      local help_row = math.floor((vim.o.lines - help_height) / 2)
      local help_col = math.floor((vim.o.columns - help_width) / 2)

      state.help_win = vim.api.nvim_open_win(help_buf, true, {
        relative = "editor",
        width = help_width,
        height = help_height,
        row = help_row,
        col = help_col,
        style = "minimal",
        border = "single",
        zindex = 200,
      })

      vim.api.nvim_win_set_option(state.help_win, "winhl", "FloatBorder:TodoBorder")

      vim.keymap.set("n", "?", function()
        if vim.api.nvim_win_is_valid(state.help_win) then
          vim.api.nvim_win_close(state.help_win, true)
          state.help_win = -1
        end
      end, { buffer = help_buf, silent = true })
    end
  end, vim.tbl_extend("force", opts, { desc = "Toggle help" }))
end

--- Open the todo float; false when another instance holds the lock.
local function open_todo(opts)
  if not acquire_lock() then
    return false
  end

  state.floating = create_floating_window(opts)
  load_todo_file(state.floating.buf)
  restore_folds(state.floating.win)
  setup_todo_keymaps(state.floating.buf)

  local win = state.floating.win
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win),
    once = true,
    callback = function()
      save_folds(win)
    end,
  })

  vim.api.nvim_create_autocmd({ "TextChanged", "InsertLeave", "FocusLost" }, {
    buffer = state.floating.buf,
    callback = function()
      save_todo_file(state.floating.buf)
    end,
  })

  vim.api.nvim_create_autocmd({ "BufWriteCmd", "BufLeave", "WinClosed" }, {
    buffer = state.floating.buf,
    callback = function()
      save_todo_file(state.floating.buf)
      release_lock()
      if vim.api.nvim_win_is_valid(state.help_win) then
        vim.api.nvim_win_close(state.help_win, true)
        state.help_win = -1
      end
    end,
  })
  return true
end

local function toggle_todo()
  if vim.api.nvim_win_is_valid(state.floating.win) then
    close_todo(state.floating.buf)
  elseif not open_todo() then
    vim.notify("Todo is already open in another instance", vim.log.levels.WARN)
  end
end

local function editor_size()
  return { width = vim.o.columns, height = vim.o.lines - vim.o.cmdheight }
end

--- Run nvim as the todo alone, filling the screen: quit when it closes, exit 2 when the lock is held.
local function open_todo_only()
  if not open_todo(vim.tbl_extend("force", editor_size(), { border = "none" })) then
    vim.cmd("cquit 2")
    return
  end
  vim.api.nvim_create_autocmd("VimResized", {
    callback = function()
      if vim.api.nvim_win_is_valid(state.floating.win) then
        vim.api.nvim_win_set_config(state.floating.win, vim.tbl_extend("force", editor_size(), {
          relative = "editor",
          row = 0,
          col = 0,
        }))
      end
    end,
  })
  vim.api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(state.floating.win),
    once = true,
    callback = vim.schedule_wrap(function()
      if vim.api.nvim_buf_get_name(0) == "" then
        vim.cmd("qall")
      end
    end),
  })
end

vim.api.nvim_create_autocmd("VimLeavePre", {
  callback = function()
    if vim.api.nvim_win_is_valid(state.floating.win) then
      save_todo_file(state.floating.buf)
      save_folds(state.floating.win)
    end
    release_lock()
  end,
})

vim.api.nvim_create_user_command("Todo", toggle_todo, {})
vim.api.nvim_create_user_command("TodoRestore", restore_todo, {})
vim.keymap.set("n", "<space>td", toggle_todo, { desc = "Toggle todo window" })

if vim.g.todo_only then
  vim.api.nvim_create_autocmd("VimEnter", { once = true, nested = true, callback = open_todo_only })
end

backup_todo()
