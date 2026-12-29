-- Leader is <Space> (set by LazyVim before plugins load). Loaded on VeryLazy via lua/config/keymaps.lua.

local keymap = vim.keymap -- for conciseness

---------------------
-- General Keymaps -------------------

-- use jk to exit insert mode
keymap.set("i", "jk", "<ESC>", { desc = "Exit insert mode with jk" })

-- delete single character without copying into register
-- keymap.set("n", "x", '"_x')

-- increment (tmux takes <C-a>; decrement is <C-x>)
keymap.set("n", "<leader>+", "<C-a>", { desc = "Increment number" }) -- increment

-- across nvim splits and tmux panes (vim-tmux-navigator); set here because this file loads after LazyVim's window maps
for key, dir in pairs({ h = "Left", j = "Down", k = "Up", l = "Right" }) do
	keymap.set("n", "<C-" .. key .. ">", "<cmd>TmuxNavigate" .. dir .. "<cr>", { desc = "Go to " .. dir .. " pane" })
end

---------------------
-- LSP (LazyVim maps the rest)
-- :lsp restart starts the new client only once the old server has exited, and lua_ls doesn't exit when asked to: kill
-- what is still running after 2 s (a no-op for a server that has exited)
keymap.set("n", "<leader>rs", function()
	local clients = vim.lsp.get_clients({ bufnr = 0 })
	if #clients == 0 then
		return vim.notify("No language server attached to this buffer", vim.log.levels.WARN)
	end
	vim.cmd("lsp restart")
	vim.defer_fn(function()
		for _, client in ipairs(clients) do
			client:stop(true)
		end
	end, 2000)
end, { desc = "Restart LSP" })

---------------------
-- git line blame (LazyVim maps the hunk keys under <leader>gh)
keymap.set("n", "<leader>tb", function()
	require("gitsigns").toggle_current_line_blame()
end, { desc = "Toggle line blame" })

---------------------
-- cheat sheet generated from the live keymaps (lua/cwchen/cheatsheet.lua)
vim.api.nvim_create_user_command("Cheatsheet", function()
	require("cwchen.cheatsheet").open()
end, { desc = "Regenerate the keymap cheat sheet and open it" })
keymap.set("n", "<leader>ch", "<cmd>Cheatsheet<CR>", { desc = "Cheat sheet (keymaps)" })
