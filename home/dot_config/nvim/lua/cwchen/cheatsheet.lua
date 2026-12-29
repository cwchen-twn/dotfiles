-- Cheat sheet of this machine's keys, generated from the live config, in four parts; a part shows where its app is
-- installed. Desktop: labwc's rc.xml (the `label:` comment above each keybind), the touchpad gestures. Terminal: kitty
-- and tmux (`list-keys -N`). Neovim: every mapping that has a description (LazyVim's, the plugins' and ours), grouped
-- by which-key's groups, plus the LSP and nvim-tree panel keys. PDF viewer: zathura's man page. Hand-written, as no
-- config holds them: the git graph rows, labwc's built-in keys (labwc-default-keys.tsv), kitty's and fcitx5's.
-- ~/.local/bin/keys (Super+/) opens the page.
--   :Cheatsheet          regenerate from this session and open the Neovim part in the browser   (<leader>ch)
--   headless (chezmoi):  nvim --headless -c 'lua require("cwchen.cheatsheet").headless()'
local M = {}

M.path = vim.fn.stdpath("data") .. "/cheatsheet.html"

local function esc(s)
	return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

-- " ff" -> "Space f f", "<C-h>" -> "Ctrl-h", "]d" -> "] d"
local function pretty(lhs)
	local leader = vim.g.mapleader or "\\"
	local out, i = {}, 1
	while i <= #lhs do
		local special = lhs:match("^<[^>]+>", i)
		if special then
			local s = special:sub(2, -2)
			s = s:gsub("^[Cc]%-", "Ctrl-"):gsub("^[Mm]%-", "Alt-"):gsub("^[Aa]%-", "Alt-"):gsub("^[Ss]%-", "Shift-")
			s = s:gsub("^[Ll]eader$", "Space")
				:gsub("^[Cc][Rr]$", "Enter")
				:gsub("^[Ee]sc$", "Esc")
				:gsub("^[Tt]ab$", "Tab")
			s = s:gsub("^[Bb][Ss]$", "Backspace"):gsub("^[Ss]pace$", "Space")
			table.insert(out, s)
			i = i + #special
		else
			local c = lhs:sub(i, i)
			table.insert(out, c == leader and "Space" or c)
			i = i + 1
		end
	end
	return table.concat(out, " ")
end

-- Comparable form of an lhs: special keys lowercased, <leader>/<Space> -> " " ("<Space>ff" == "<leader>ff" == " ff")
local function norm(lhs)
	return (
		lhs:gsub("<[^>]+>", function(t)
			t = t:lower()
			return (t == "<space>" or t == "<leader>") and " " or t
		end)
	)
end

-- which-key group prefixes (" f" -> "file/find")
local function groups()
	local res = {}
	local ok, cfg = pcall(require, "which-key.config")
	if not ok or not cfg.mappings then
		return res
	end
	for _, m in ipairs(cfg.mappings) do
		if m.group and m.lhs and m.desc and m.desc ~= "" then
			res[norm(m.lhs)] = m.desc
		end
	end
	return res
end

local function category(lhs, grp)
	lhs = norm(lhs)
	for n = #lhs - 1, 1, -1 do
		local g = grp[lhs:sub(1, n)]
		if g then
			return g
		end
	end
	local first = lhs:sub(1, 1)
	if first == " " then
		return "leader"
	end
	return ({ g = "goto / g-commands", ["["] = "prev", ["]"] = "next", z = "folds / view" })[first] or "general"
end

-- gitsigns' maps are buffer-local like the language server's, but belong with their which-key group
local function is_hunk_key(m)
	return norm(m.lhs):find("^ gh") ~= nil or (m.desc or ""):find("Hunk") ~= nil
end

local MODES = { n = "normal", x = "visual", i = "insert", t = "terminal" }

-- lazy.nvim keys declared with `ft =` exist only as buffer-local maps in buffers of that filetype, so a live scan of
-- one buffer misses them: read them from the plugin specs instead, with the filetype appended to the description.
local function ft_keys()
	local ok, res = pcall(function()
		local Plugin, Keys = require("lazy.core.plugin"), require("lazy.core.handler.keys")
		local out = {}
		for _, p in pairs(require("lazy.core.config").plugins) do
			for _, k in pairs(Keys.resolve(Plugin.values(p, "keys", true))) do
				if k.ft and k.desc and k.desc ~= "" then
					local ft = type(k.ft) == "string" and { k.ft } or k.ft
					table.insert(out, { lhs = k.lhs, mode = k.mode, desc = k.desc, ft = ft })
				end
			end
		end
		return out
	end)
	return ok and res or {}
end

local function collect(bufnr)
	local grp, rows, seen = groups(), {}, {}
	-- the current buffer's maps that lazy.nvim set from an ft spec: listed once, from the spec, with the filetype
	local fts, from_spec = ft_keys(), {}
	local buf_ft = bufnr and vim.bo[bufnr].filetype or ""
	for _, k in ipairs(fts) do
		if vim.tbl_contains(k.ft, buf_ft) then
			from_spec[k.mode .. "\0" .. norm(k.lhs)] = true
		end
	end
	local function add(m, mode, origin, tag)
		local desc = m.desc
		if not desc or desc == "" or m.lhs:find("^<Plug>") or m.lhs:find("^<SNR>") then
			return
		end
		-- noise: Neovim's built-in defaults (":help v_#-default") and auto-pair insert behavior (mini.pairs)
		if desc:find("^:help ") or desc:find("action for .* pair$") or desc:find("^MiniPairs") then
			return
		end
		local key = mode .. "\0" .. m.lhs .. "\0" .. (tag or "")
		if seen[key] then
			return
		end
		seen[key] = true
		local cat = origin == "lsp" and "code (language server)" or category(m.lhs, grp)
		table.insert(rows, { cat = cat, mode = MODES[mode], key = pretty(m.lhs), desc = desc })
	end
	for mode in pairs(MODES) do
		if bufnr then -- buffer-local first: LSP and git hunk keys override globals of the same name
			for _, m in ipairs(vim.api.nvim_buf_get_keymap(bufnr, mode)) do
				if not from_spec[mode .. "\0" .. norm(m.lhs)] then
					local lsp = #vim.lsp.get_clients({ bufnr = bufnr }) > 0 and not is_hunk_key(m)
					add(m, mode, lsp and "lsp" or nil)
				end
			end
		end
		for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
			add(m, mode)
		end
	end
	for _, k in ipairs(fts) do
		if MODES[k.mode] then
			local ft = table.concat(k.ft, ", ")
			-- keyed by filetype too: a global map of the same lhs doesn't hide it
			add({ lhs = k.lhs, desc = k.desc .. " (" .. ft .. ")" }, k.mode, nil, ft)
		end
	end
	return rows
end

local function tree_keys()
	local ok, km = pcall(function()
		require("lazy").load({ plugins = { "nvim-tree.lua" } })
		local k = require("nvim-tree.keymap")
		return (k.get_keymap and k.get_keymap()) or k.get_keymap_default()
	end)
	local rows, by_key = {}, {}
	if ok and km then
		-- nvim-tree maps some keys in normal and visual mode (act on a selection): one row, marked "visual too"
		for _, m in ipairs(km) do
			if m.desc and m.desc ~= "" then
				local row = { key = pretty(m.lhs), desc = (m.desc:gsub("^nvim%-tree: ", "")) }
				local id = row.key .. "\0" .. row.desc
				if not by_key[id] then
					by_key[id] = row
					table.insert(rows, row)
				end
				if m.mode == "x" or m.mode == "v" then
					by_key[id].visual = true
				end
			end
		end
		table.sort(rows, function(a, b)
			return a.desc < b.desc
		end)
	end
	return rows
end

local ZATHURA_GROUPS = { "General", "Index mode", "Mouse bindings" } -- the other modes only repeat General's keys
local ROFF = { ["-"] = "-", ["&"] = "", e = "\\", ["(aq"] = "'", ["(dq"] = '"' }
local ZATHURA_NAMES = { space = "Space", Escape = "Esc", Return = "Enter", BackSpace = "Backspace" }

local function unroff(s)
	local function sub(e)
		return ROFF[e] or error("unknown roff escape \\" .. e, 0)
	end
	return (s:gsub("\\f[BIRP]", ""):gsub("\\(%(..)", sub):gsub("\\([^(])", sub))
end

-- "^r" -> "Ctrl-r", "<S-space>" -> "Shift-Space", "gg" -> "g g" (like the rest of the sheet); names stay whole
local function zathura_key(k)
	k = k:gsub("^%^(.)", "Ctrl-%1"):gsub("^<(.+)>$", "%1"):gsub("%f[%a]S%-", "Shift-")
	k = k:gsub("%a+", ZATHURA_NAMES)
	return (k:gsub("^([gmnz'])(.)$", "%1 %2"))
end

-- Rows of the manual's "MOUSE AND KEY BINDINGS" section, in its order: a group name at the outer indent, then entries
-- of .TP, .B <keys> and description lines. Anything else raises, so a new layout is reported instead of half-listed.
local function parse_zathura(lines)
	local rows, found, inside, depth, group, row = {}, {}, false, 0, nil, nil
	local wanted = {}
	for _, g in ipairs(ZATHURA_GROUPS) do
		wanted[g] = true
	end
	for _, line in ipairs(lines) do
		if line:find("^%.SH ") then
			if inside then
				break
			end
			inside = line:find("MOUSE AND KEY BINDINGS", 1, true) ~= nil
		elseif inside then
			local req, arg = line:match("^%.(%a+)%s*(.*)")
			if req == "INDENT" then
				depth = depth + 1
			elseif req == "UNINDENT" then
				depth, row = depth - 1, nil
			elseif req == "TP" then
				row = nil
			elseif req == "B" and not row then
				local keys = vim.tbl_map(zathura_key, vim.split(unroff(arg), ", ", { plain = true }))
				row = { keys = keys, desc = "", group = group }
				if wanted[group] then
					found[group] = true
					table.insert(rows, row)
				end
			elseif req ~= "sp" and req ~= "br" then
				if line:find("^[.']") or (depth > 0 and not row) then
					error("unexpected line in the manual: " .. line, 0)
				elseif depth == 0 then
					group = unroff(line)
				else
					row.desc = vim.trim(row.desc .. " " .. unroff(line))
				end
			end
		end
	end
	for _, g in ipairs(ZATHURA_GROUPS) do
		if not found[g] then
			error("no " .. g .. " keys in the manual", 0)
		end
	end
	return rows
end

-- nil without zathura; nil and the reason when its manual can't be read or parsed
local function zathura_keys()
	if vim.fn.executable("zathura") == 0 then
		return nil
	end
	local ok, res = pcall(function()
		-- stdout only: man warns on stderr (a locale that isn't generated) and still finds the page
		local man = vim.system({ "man", "-w", "1", "zathura" }, { text = true }):wait()
		local path = vim.split(man.stdout, "\n")[1]
		if man.code ~= 0 or path == "" then
			error("man -w 1 zathura found no manual", 0)
		end
		local page = vim.system({ "gzip", "-dcf", path }, { text = true }):wait()
		if page.code ~= 0 then
			error("can't read " .. path, 0)
		end
		local lines = vim.split(page.stdout, "\n", { trimempty = true })
		return parse_zathura(lines)
	end)
	if ok then
		return res
	end
	return nil, tostring(res)
end

local function read_lines(path)
	if vim.fn.filereadable(path) == 0 then
		error("can't read " .. path, 0)
	end
	return vim.fn.readfile(path)
end

local function config_home()
	local dir = vim.env.XDG_CONFIG_HOME
	return (dir and dir ~= "") and dir or (vim.env.HOME .. "/.config")
end

local LABWC_MODS = { W = "Super", C = "Ctrl", A = "Alt", S = "Shift" }
local LABWC_NAMES = { slash = "/", Return = "Enter" }

-- "C-A-S-Left" -> "Ctrl-Alt-Shift-Left", "XF86_AudioPlay" -> "Audio Play"
local function labwc_key(k)
	local out = {}
	while k:match("^[WCAS]%-.") do
		table.insert(out, LABWC_MODS[k:sub(1, 1)])
		k = k:sub(3)
	end
	local media = k:match("^XF86_?(.+)$")
	if media then
		-- "MonBrightnessUp" -> "Screen Brightness Up"
		k = media:gsub("^Mon", "Screen"):gsub("^Kbd", "Keyboard"):gsub("(%l)(%u)", "%1 %2")
	else
		k = LABWC_NAMES[k] or k
	end
	table.insert(out, k)
	return table.concat(out, "-")
end

-- Comparable form: labwc reads XF86_AudioMute (ours) and XF86AudioMute (its own docs) as the same key
local function labwc_norm(k)
	return (k:gsub("XF86_", "XF86"):lower())
end

-- The deployed rc.xml: each <keybind> with the `<!-- label: ... -->` line above it (make lint keeps them there), and
-- whether <default /> loads labwc's built-in keys too
local function parse_rc(lines)
	local rows, by_key, defaults, label = {}, {}, false, nil
	for _, line in ipairs(lines) do
		local key = line:match('^%s*<keybind key="([^"]+)">')
		if key then
			local row = { key = labwc_key(key), desc = label or "(no label)" }
			table.insert(rows, row)
			by_key[labwc_norm(key)] = row
		end
		defaults = defaults or line:match("^%s*<default%s*/>") ~= nil
		label = line:match("^%s*<!%-%- label: (.-) %-%->%s*$")
	end
	if #rows == 0 then
		error("no <keybind> in rc.xml", 0)
	end
	return rows, by_key, defaults
end

local LABWC_DOC = "/usr/share/doc/labwc/rc.xml.all.gz"

-- The keys the installed labwc binds by default, from its documentation: they change between releases. nil without it.
local function documented_defaults()
	if vim.fn.filereadable(LABWC_DOC) == 0 then
		return nil
	end
	local doc = vim.system({ "gzip", "-dcf", LABWC_DOC }, { text = true }):wait()
	local keys = {}
	-- its commented-out keybinds are examples
	for key in (doc.stdout or ""):gsub("<!%-%-.-%-%->", ""):gmatch('<keybind key="([^"]+)"') do
		keys[labwc_norm(key)] = true
	end
	if doc.code ~= 0 or not next(keys) then
		error("no keybinds in " .. LABWC_DOC, 0)
	end
	return keys
end

-- labwc's built-in keys (its docs hold no descriptions, so the list does) that this labwc has and our rc.xml doesn't
-- rebind
local function parse_defaults(lines, bound, documented)
	local rows = {}
	for _, line in ipairs(lines) do
		local key, desc = line:match("^([^\t]+)\t(.+)$")
		if not key then
			error("unexpected line in labwc-default-keys.tsv: " .. line, 0)
		end
		if not bound[labwc_norm(key)] and (not documented or documented[labwc_norm(key)]) then
			table.insert(rows, { key = labwc_key(key), desc = desc })
		end
	end
	return rows
end

local SENDKEY_MODS = { ctrl = "C", alt = "A", shift = "S", super = "W", logo = "W", win = "W" }

-- libinput-gestures.conf's `gesture <type> <direction> [fingers] <command>`. A sendkey command is described by the
-- label of the labwc key it presses.
local function parse_gestures(lines, by_key)
	local rows = {}
	for _, line in ipairs(lines) do
		if line:match("^%s*gesture%s") then
			local kind, dir, fingers, command = line:match("^%s*gesture%s+(%a+)%s+([%a_]+)%s+(%d+)%s+(.-)%s*$")
			if not kind then
				error("unexpected gesture line: " .. line, 0)
			end
			local desc = command
			local combo = command:match("^%S*sendkey%s+(%S+)$")
			if combo then
				local parts = vim.split(combo, "+", { plain = true })
				for i = 1, #parts - 1 do
					parts[i] = SENDKEY_MODS[parts[i]:lower()] or parts[i]
				end
				local key = table.concat(parts, "-")
				local bound = by_key[labwc_norm(key)]
				desc = bound and bound.desc or ("Sends " .. labwc_key(key))
			end
			table.insert(rows, { key = fingers .. "-finger " .. kind .. " " .. dir, desc = desc })
		end
	end
	if #rows == 0 then
		error("no gesture lines", 0)
	end
	return rows
end

-- A section's rows, or its error: the page says so instead of listing half of them
local function section(title, sections, errors, get)
	local ok, rows = pcall(get)
	if not ok then
		table.insert(errors, title .. ": " .. tostring(rows))
		table.insert(sections, { title = title, error = tostring(rows) })
	elseif #rows > 0 then
		table.insert(sections, { title = title, rows = rows })
	end
end

local function has(exe)
	return vim.fn.executable(exe) == 1
end

-- The desktop session's keys: never on macOS, nor on a server (no labwc, and chezmoi doesn't deploy its config)
local function desktop_sections(errors)
	local sections = {}
	local rc = config_home() .. "/labwc/rc.xml"
	if vim.uv.os_uname().sysname == "Darwin" or not has("labwc") or vim.fn.filereadable(rc) == 0 then
		return sections
	end
	local ok, rows, by_key, defaults = pcall(function()
		return parse_rc(read_lines(rc))
	end)
	section("labwc", sections, errors, function()
		return ok and rows or error(rows, 0)
	end)
	if ok and defaults then
		section("labwc built-in", sections, errors, function()
			local list = read_lines(vim.fn.stdpath("config") .. "/labwc-default-keys.tsv")
			return parse_defaults(list, by_key, documented_defaults())
		end)
	end
	local gestures = config_home() .. "/libinput-gestures.conf"
	if ok and has("libinput-gestures") and vim.fn.filereadable(gestures) == 1 then
		section("touchpad gestures", sections, errors, function()
			return parse_gestures(read_lines(gestures), by_key)
		end)
	end
	if has("fcitx5") then
		section("input method (fcitx5)", sections, errors, function()
			return { { key = "Ctrl-Space", desc = "Switch input method" } }
		end)
	end
	return sections
end

local TMUX_MODS = { C = "Ctrl", M = "Alt", S = "Shift" }
local TMUX_NAMES = { DC = "Delete", IC = "Insert", PPage = "Page Up", NPage = "Page Down", BTab = "Shift-Tab" }

-- "C-M-x" -> "Ctrl-Alt-x", "PPage" -> "Page Up"
local function tmux_key(k)
	local out = {}
	while k:match("^[CMS]%-.") do
		table.insert(out, TMUX_MODS[k:sub(1, 1)])
		k = k:sub(3)
	end
	table.insert(out, TMUX_NAMES[k] or k)
	return table.concat(out, "-")
end

-- The part of ~/.tmux.conf that makes bindings: the prefix, bind and unbind lines. Nothing else reaches the private
-- server, above all not the plugin lines and `run .../tpm`: tmux-continuum would restore or save over real sessions.
local function tmux_bindings(lines)
	local kept = {}
	for _, line in ipairs(lines) do
		local l = vim.trim(line)
		local cmd = l:match("^(%S+)")
		if
			cmd == "bind"
			or cmd == "bind-key"
			or cmd == "unbind"
			or cmd == "unbind-key"
			or l:match("^set%S*%s+%-g%s+prefix2?%s+%S+$")
		then
			-- an unescaped `;` outside quotes would end the binding and run what follows while loading
			local bare = l:gsub("\\.", ""):gsub('"[^"]*"', ""):gsub("'[^']*'", "")
			if bare:find(";", 1, true) or l:find("[\\{]$") or l:find("@plugin", 1, true) then
				error("won't load this .tmux.conf line: " .. l, 0)
			end
			table.insert(kept, l)
		end
	end
	return kept
end

local TMUX_TABLES = {
	{ table = "prefix", title = "tmux, after %s" },
	{ table = "root", title = "tmux, without the prefix" },
	{ table = "copy-mode-vi", title = "tmux copy mode (%s [)" },
}

-- tmux's defaults and ~/.tmux.conf's bindings that have a note, from a private server on its own socket, which exits
-- when the command ends
local function tmux_sections(errors)
	local sections = {}
	if not has("tmux") then
		return sections
	end
	local ok, res = pcall(function()
		local conf = vim.env.HOME .. "/.tmux.conf"
		local filtered, sock = vim.fn.tempname(), vim.fn.tempname()
		vim.fn.writefile(vim.fn.filereadable(conf) == 1 and tmux_bindings(vim.fn.readfile(conf)) or {}, filtered)
		-- source-file, not -f: an error in the file then fails the command
		local cmd = { "tmux", "-S", sock, "-f", "/dev/null", "start-server", ";", "source-file", filtered }
		vim.list_extend(cmd, { ";", "show-options", "-gv", "prefix" })
		for _, t in ipairs(TMUX_TABLES) do
			vim.list_extend(cmd, { ";", "display-message", "-p", "@@" .. t.table })
			vim.list_extend(cmd, { ";", "list-keys", "-N", "-P", "", "-T", t.table })
		end
		local done, out = pcall(function()
			return vim.system(cmd, { text = true, env = { TMUX = "" } }):wait(10000)
		end)
		vim.system({ "tmux", "-S", sock, "kill-server" }):wait(5000) -- ours only; normally already gone
		vim.fn.delete(sock)
		vim.fn.delete(filtered)
		if not done or out.code ~= 0 then
			error("tmux failed: " .. vim.trim(done and out.stderr or tostring(out)), 0)
		end
		local keys, current, prefix = {}, nil, nil
		for line in vim.gsplit(out.stdout, "\n", { trimempty = true }) do
			local marker = line:match("^@@(.+)$")
			if marker then
				current, keys[marker] = marker, {}
			elseif not current then
				prefix = tmux_key(line)
			else
				local key, desc = line:match("^%s*(%S+)%s+(.+)$")
				if not key then
					error("unexpected line from tmux list-keys: " .. line, 0)
				end
				key = tmux_key(key)
				table.insert(keys[current], { key = current == "prefix" and prefix .. " " .. key or key, desc = desc })
			end
		end
		if not prefix or not keys.prefix or #keys.prefix == 0 then
			error("tmux listed no keys", 0)
		end
		return { keys = keys, prefix = prefix }
	end)
	if not ok then
		table.insert(errors, "tmux: " .. tostring(res))
		return { { title = "tmux", error = tostring(res) } }
	end
	for _, t in ipairs(TMUX_TABLES) do
		if #res.keys[t.table] > 0 then
			table.insert(sections, { title = t.title:format(res.prefix), rows = res.keys[t.table] })
		end
	end
	return sections
end

local function terminal_sections(errors)
	local sections = {}
	if has("kitty") then
		section("kitty", sections, errors, function()
			return { { key = "Shift-Enter", desc = "New line without sending (Claude Code)" } }
		end)
	end
	vim.list_extend(sections, tmux_sections(errors))
	return sections
end

local function lazyvim_version()
	local ok, lock = pcall(function()
		return vim.json.decode(table.concat(vim.fn.readfile(vim.fn.stdpath("config") .. "/lazy-lock.json"), "\n"))
	end)
	local dir = vim.fn.stdpath("data") .. "/lazy/LazyVim"
	local tag = vim.fn.systemlist({ "git", "-C", dir, "describe", "--tags", "--abbrev=0", "--match", "v*" })[1]
	return (vim.v.shell_error == 0 and tag) or (ok and lock.LazyVim and lock.LazyVim.commit:sub(1, 8)) or "?"
end

local CSS = [[
:root{--bg:#171426;--panel:#22162f;--text:#d6e2f5;--muted:#8b9bbd;--accent:#5c729d;--key:#b7cef1;--line:#2e2a45}
@media (prefers-color-scheme: light){:root{--bg:#f6f7fb;--panel:#fff;--text:#1d2233;--muted:#5b6478;--accent:#3d5a8f;--key:#24324f;--line:#dde2ee}}
*{box-sizing:border-box}body{margin:0;padding:24px 16px;background:var(--bg);color:var(--text);font:14px/1.45 system-ui,sans-serif}
header,nav,.bar{max-width:1400px;margin:0 auto}h1{margin:0 0 4px;font-size:22px}.meta{color:var(--muted);font-size:12px}
.bar{position:sticky;top:0;background:var(--bg);padding:8px 0;margin-bottom:8px}a{color:var(--accent)}nav a{margin-right:12px}
input{width:100%;max-width:420px;padding:8px 10px;border-radius:8px;border:1px solid var(--line);background:var(--panel);color:var(--text);font-size:14px}
main{max-width:1400px;margin:0 auto;columns:3 360px;column-gap:16px}
section{break-inside:avoid;background:var(--panel);border:1px solid var(--line);border-radius:10px;padding:10px 12px;margin:0 0 16px}
h2{margin:0 0 6px;font-size:13px;text-transform:uppercase;letter-spacing:.06em;color:var(--accent)}
table{width:100%;border-collapse:collapse}td{padding:3px 0;vertical-align:top;border-top:1px solid var(--line)}tr:first-child td{border-top:0}
td.k{white-space:nowrap;padding-right:10px;width:1%}kbd{font:12px/1.2 ui-monospace,monospace;color:var(--key);background:var(--bg);border:1px solid var(--line);border-radius:4px;padding:1px 5px}
td.w{white-space:normal;width:45%}td.w kbd{display:inline-block}.m{color:var(--muted);font-size:11px;margin-left:4px}.intro,.note{max-width:1400px;margin:0 auto 16px;color:var(--muted)}
.part{scroll-margin-top:56px}h2.title{max-width:1400px;margin:24px auto 8px;font-size:18px;text-transform:none;letter-spacing:0;color:var(--text)}
section.long{column-span:all;margin-top:16px}section.long table,section.long tbody{display:block}section.long tbody{columns:3 360px;column-gap:24px}
section.long tr{display:flex;break-inside:avoid;border-top:1px solid var(--line)}section.long td{border-top:0}section.long td.k{width:11em;flex:none}
@media print{body{background:#fff;color:#000;padding:0;font-size:10px}nav,.bar,.intro{display:none}main{columns:3}section{border:1px solid #ccc}kbd{color:#000;background:#fff}}
]]

local JS = [[
const q=document.getElementById('q'),focus=()=>q.focus({preventScroll:true});focus();
// again after load: going to an anchor takes the focus away
addEventListener('load',()=>setTimeout(focus));
q.addEventListener('input',()=>{const t=q.value.toLowerCase();
document.querySelectorAll('section').forEach(s=>{let any=false;s.querySelectorAll('tr').forEach(r=>{const hit=!t||r.textContent.toLowerCase().includes(t);r.style.display=hit?'':'none';any=any||hit});s.style.display=any?'':'none'});
document.querySelectorAll('.part').forEach(p=>{p.style.display=!t||[...p.querySelectorAll('section')].some(s=>s.style.display!=='none')?'':'none'})});
]]

-- The page that opens the sheet at its Neovim part
local function neovim_page()
	return (M.path:gsub("%.html$", "-neovim.html"))
end

function M.write(bufnr)
	local rows = collect(bufnr)
	local cats, order = {}, {}
	for _, r in ipairs(rows) do
		if not cats[r.cat] then
			cats[r.cat] = {}
			table.insert(order, r.cat)
		end
		table.insert(cats[r.cat], r)
	end
	table.sort(order, function(a, b)
		local pa, pb = a == "general" and 0 or 1, b == "general" and 0 or 1
		return pa == pb and a < b or pa < pb
	end)
	local errors = {}
	local desktop, terminal = desktop_sections(errors), terminal_sections(errors)
	local zathura, zathura_err = zathura_keys()
	if zathura_err then
		table.insert(errors, "zathura: " .. zathura_err)
	end
	local parts = {}
	if #desktop > 0 then
		table.insert(parts, { id = "desktop", title = "Desktop" })
	end
	if #terminal > 0 then
		table.insert(parts, { id = "terminal", title = "Terminal" })
	end
	table.insert(parts, { id = "neovim", title = "Neovim" })
	if zathura or zathura_err then
		table.insert(parts, { id = "pdf", title = "PDF viewer" })
	end
	local h = {
		"<!doctype html><html lang=en><head><meta charset=utf-8><meta name=viewport content='width=device-width,initial-scale=1'>",
		"<title>Cheat sheet</title><style>" .. CSS .. "</style></head><body><header><h1>Cheat sheet</h1>",
		string.format(
			"<div class=meta>Generated %s from the live config. Regenerate: <kbd>:Cheatsheet</kbd> or <kbd>Space c h</kbd> in Neovim</div></header>",
			os.date("%Y-%m-%d %H:%M")
		),
		"<nav>",
	}
	for _, p in ipairs(parts) do
		table.insert(h, string.format("<a href='#%s'>%s</a>", p.id, p.title))
	end
	table.insert(h, "</nav>")
	table.insert(
		h,
		"<div class=bar><input id=q placeholder='Filter: type a key or a word (e.g. git, rename, Space f)'></div>"
	)
	local function open_part(id, title)
		table.insert(h, string.format("<div class=part id=%s><h2 class=title>%s</h2>", id, title))
	end
	local function add_sections(sections)
		table.insert(h, "<main>")
		for _, s in ipairs(sections) do
			table.insert(
				h,
				string.format(
					"<section%s><h2>%s</h2><table>",
					#(s.rows or {}) > 40 and " class=long" or "",
					esc(s.title)
				)
			)
			if s.error then
				table.insert(h, "<tr><td>Keys not listed: " .. esc(s.error) .. "</td></tr>")
			end
			for _, r in ipairs(s.rows or {}) do
				table.insert(
					h,
					string.format("<tr><td class=k><kbd>%s</kbd></td><td>%s</td></tr>", esc(r.key), esc(r.desc))
				)
			end
			table.insert(h, "</table></section>")
		end
		table.insert(h, "</main></div>")
	end
	if #desktop > 0 then
		open_part("desktop", "Desktop")
		table.insert(
			h,
			"<p class=note><kbd>Super</kbd> is the Command key on Apple keyboards, the Windows key elsewhere.</p>"
		)
		add_sections(desktop)
	end
	if #terminal > 0 then
		open_part("terminal", "Terminal")
		add_sections(terminal)
	end
	open_part("neovim", "Neovim")
	table.insert(
		h,
		string.format(
			"<p class=intro>Neovim %s &middot; LazyVim %s &middot; %d mappings. Leader is <kbd>Space</kbd>. In Neovim, press <kbd>Space</kbd> (or <kbd>g</kbd>, <kbd>]</kbd>, <kbd>z</kbd>) and wait: the which-key popup shows the same keys live. Mode is normal unless marked.</p><main>",
			esc(tostring(vim.version())),
			esc(lazyvim_version()),
			#rows
		)
	)
	for _, cat in ipairs(order) do
		table.sort(cats[cat], function(a, b)
			return a.key < b.key
		end)
		table.insert(h, "<section><h2>" .. esc(cat) .. "</h2><table>")
		for _, r in ipairs(cats[cat]) do
			table.insert(
				h,
				string.format(
					"<tr><td class=k><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					esc(r.key),
					r.mode ~= "normal" and ("<span class=m>" .. r.mode .. "</span>") or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section>")
	end
	local tree = tree_keys()
	if #tree > 0 then
		table.insert(h, "<section><h2>file tree panel (Space e e)</h2><table>")
		for _, r in ipairs(tree) do
			table.insert(
				h,
				string.format(
					"<tr><td class=k><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					esc(r.key),
					r.visual and "<span class=m>visual too</span>" or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section>")
	end
	-- Flog's keys exist only inside its buffer (ftplugin and our gD), so a live scan of normal buffers misses them
	table.insert(h, "<section><h2>git graph (Space g v)</h2><table>")
	for _, r in ipairs({
		{ "gD", "Commit in diffview (side-by-side diffs)" },
		{ "Enter", "Commit's changes in a split" },
		{ "d d", "Diff the commit against its parent" },
		{ "g ?", "All Flog keys" },
		{ "g q", "Close the graph" },
	}) do
		table.insert(h, string.format("<tr><td class=k><kbd>%s</kbd></td><td>%s</td></tr>", esc(r[1]), esc(r[2])))
	end
	table.insert(h, "</table></section>")
	table.insert(h, "</main></div>")
	if zathura or zathura_err then
		open_part("pdf", "PDF viewer")
		table.insert(h, "<main><section><h2>PDF viewer (zathura)</h2><table>")
		if zathura_err then
			table.insert(
				h,
				"<tr><td>Keys not listed: " .. esc(zathura_err) .. ". See <kbd>man zathura</kbd>.</td></tr>"
			)
		end
		-- up to six keys in a row: one <kbd> each, in a column that wraps (class w)
		for _, r in ipairs(zathura or {}) do
			table.insert(
				h,
				string.format(
					"<tr><td class='k w'><kbd>%s</kbd>%s</td><td>%s</td></tr>",
					table.concat(vim.tbl_map(esc, r.keys), "</kbd> <kbd>"),
					r.group ~= "General" and ("<span class=m>" .. esc(r.group) .. "</span>") or "",
					esc(r.desc)
				)
			)
		end
		table.insert(h, "</table></section></main></div>")
	end
	table.insert(h, "<script>" .. JS .. "</script></body></html>")
	vim.fn.mkdir(vim.fn.fnamemodify(M.path, ":h"), "p")
	vim.fn.writefile(vim.split(table.concat(h, "\n"), "\n"), M.path)
	-- xdg-open drops the #fragment of a file:// URL: this sibling page is how the Neovim part opens at its anchor
	local target = vim.fn.fnamemodify(M.path, ":t") .. "#neovim"
	vim.fn.writefile({
		"<!doctype html><meta charset=utf-8><title>Cheat sheet: Neovim</title>",
		"<meta http-equiv=refresh content='0; url=" .. esc(target) .. "'>",
		"<a href='" .. esc(target) .. "'>Neovim keys</a>",
	}, neovim_page())
	return M.path, #rows, #errors > 0 and table.concat(errors, "; ") or nil
end

-- From a running session: include the LSP keys of the current buffer when a server is attached.
function M.open()
	local path, n, err = M.write(vim.api.nvim_get_current_buf())
	vim.notify(string.format("Cheat sheet: %d mappings -> %s", n, path))
	if err then
		vim.notify("Cheat sheet: keys not listed: " .. err, vim.log.levels.WARN)
	end
	vim.ui.open(neovim_page())
end

-- For chezmoi/scripts: load everything LazyVim loads lazily, attach a language server and gitsigns to a scratch Lua
-- file so their keys are included, write the file, quit.
function M.headless()
	-- `-c` runs before VimEnter, and which-key only registers its groups after startup: wait for it
	if vim.v.vim_did_enter == 0 then
		vim.api.nvim_create_autocmd("VimEnter", {
			once = true,
			callback = function()
				vim.defer_fn(M.headless, 500)
			end,
		})
		return
	end
	vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" })
	vim.wait(1500) -- which-key and LazyVim's keymaps load on VeryLazy
	-- tracked in a throwaway repo: gitsigns sets its keys only on files git knows
	local dir = vim.fn.tempname()
	local tmp = dir .. "/keys.lua"
	vim.fn.mkdir(dir, "p")
	vim.fn.writefile({ "local x = 1", "return x" }, tmp)
	for _, args in ipairs({ { "init", "-q" }, { "add", "keys.lua" } }) do
		pcall(function()
			vim.system(vim.list_extend({ "git", "-C", dir }, args)):wait()
		end)
	end
	vim.cmd("edit " .. vim.fn.fnameescape(tmp))
	local buf = vim.api.nvim_get_current_buf()
	vim.wait(30000, function()
		return #vim.lsp.get_clients({ bufnr = buf }) > 0
	end, 500)
	local has_hunks = vim.wait(5000, function()
		return vim.b[buf].gitsigns_status_dict ~= nil
	end, 100)
	vim.wait(1000) -- let LspAttach and gitsigns' on_attach set their keys
	local path, n, err = M.write(buf)
	if not has_hunks then
		err = (err and err .. "; " or "") .. "git hunks: gitsigns didn't attach"
	end
	-- one line: the chezmoi script keeps only the last
	local note = err and (" (keys not listed: " .. err:gsub("\n", " ") .. ")") or ""
	io.stdout:write(string.format("cheat sheet: %d mappings -> %s%s\n", n, path, note))
	vim.fn.delete(dir, "rf")
	vim.cmd("qa!")
end

return M
