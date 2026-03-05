#!/data/data/com.termux/files/usr/bin/lua

-- ── Warna ANSI ──────────────────────────────────────────────
local R  = "\27[0;31m"
local G  = "\27[0;32m"
local Y  = "\27[1;33m"
local C  = "\27[0;36m"
local B  = "\27[1m"
local NC = "\27[0m"

local DEST = "/storage/emulated/0/Download"

-- ── Helper ──────────────────────────────────────────────────
local function p(s)  io.write((s or "") .. "\n"); io.flush() end
local function pr(s) io.write(s or "");            io.flush() end

local function exec(cmd)
  local h   = io.popen(cmd .. " 2>&1")
  local out = h:read("*a")
  h:close()
  return out
end

local function exec_ret(cmd)
  local ret = os.execute(cmd .. " >/dev/null 2>&1")
  return (ret == true or ret == 0)
end

local function file_exists(path)
  if not path then return false end
  local f = io.open(path, "r")
  if f then f:close(); return true end
  return false
end

local function file_size(path)
  local h = io.popen("du -h '" .. path .. "' | cut -f1")
  local s = h:read("*l"); h:close()
  return s or "?"
end

local function restore_tty() os.execute("stty sane 2>/dev/null") end

local function trim(s) return (s or ""):match("^%s*(.-)%s*$") end

local function trunc(s, max)
  s = s or "?"
  if #s > max then return s:sub(1, max-3) .. "..." end
  return s
end

local function divider()
  p(C .. "  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━" .. NC)
end

-- ── Banner ──────────────────────────────────────────────────
local function banner()
  os.execute("clear")
  p(C .. B)
  p("  ╔════════════════════════════════════════╗")
  p("  ║   🔽  MediaFire & PixelDrain Installer ║")
  p("  ╚════════════════════════════════════════╝")
  p(NC)
end

-- ── Cek deps ────────────────────────────────────────────────
local function check_deps()
  for _, dep in ipairs({"curl", "wget"}) do
    local out = exec("command -v " .. dep)
    if trim(out) == "" then
      p(Y .. "  [*] Installing " .. dep .. "..." .. NC)
      os.execute("pkg install -y " .. dep .. " >/dev/null 2>&1")
    end
  end
  if not file_exists(DEST) then
    p(Y .. "  [*] Setup storage..." .. NC)
    os.execute("termux-setup-storage; sleep 2")
  end
  os.execute("mkdir -p '" .. DEST .. "'")
end

-- ── Detect tipe URL ─────────────────────────────────────────
local function detect_type(url)
  if url:match("pixeldrain%.com/l/") then return "pd_list"
  elseif url:match("pixeldrain%.com/u/") then return "pd_file"
  elseif url:match("mediafire%.com/folder") then return "mf_folder"
  elseif url:match("mediafire%.com") then return "mf_file"
  else return "unknown"
  end
end

-- ── Parse pilihan: "1", "1,3", "2-5", "all" ─────────────────
local function parse_selection(input, max)
  input = trim(input):lower()
  if input == "all" or input == "" then
    local sel = {}
    for i = 1, max do table.insert(sel, i) end
    return sel
  end

  local selected, seen = {}, {}
  for part in (input .. ","):gmatch("([^,]+),") do
    part = trim(part)
    local a, b = part:match("^(%d+)%-(%d+)$")
    if a and b then
      a, b = tonumber(a), tonumber(b)
      if a > b then a, b = b, a end
      for i = a, math.min(b, max) do
        if not seen[i] then table.insert(selected, i); seen[i] = true end
      end
    else
      local n = tonumber(part)
      if n and n >= 1 and n <= max and not seen[n] then
        table.insert(selected, n); seen[n] = true
      end
    end
  end

  table.sort(selected)
  return selected
end

-- ── Tampilkan daftar file & minta pilihan ───────────────────
local function ask_selection(files, label)
  divider()
  p(B .. "  📂 " .. label .. NC)
  p(string.format("  %d file ditemukan:\n", #files))
  for i, f in ipairs(files) do
    p(string.format("  %s[%2d]%s %s", C, i, NC, trunc(f.name, 36)))
  end
  p("")
  p("  Pilih file yang ingin didownload:")
  p(Y .. "  Contoh: 1  |  1,3,5  |  2-4  |  all" .. NC)
  divider()
  pr(B .. "  Pilihan: " .. NC)
  local input = io.read("*l") or "all"
  p("")

  local sel = parse_selection(input, #files)
  if #sel == 0 then
    p(Y .. "  [!] Pilihan tidak valid, pilih semua" .. NC)
    sel = parse_selection("all", #files)
  end

  p(G .. "  [✓] " .. #sel .. " file dipilih" .. NC)
  p("")
  return sel
end

-- ════════════════════════════════════════════════════════════
-- ── MEDIAFIRE ───────────────────────────────────────────────
-- ════════════════════════════════════════════════════════════

local MF_UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/120.0.0.0 Safari/537.36"

local function mf_fetch_html(url)
  return exec(string.format(
    "curl -s -L -H 'User-Agent: %s' -H 'Referer: https://www.mediafire.com/' '%s'",
    MF_UA, url))
end

-- Single file → name, link, err
local function mf_file(url)
  local html = mf_fetch_html(url)
  local candidates = {}
  for lnk in html:gmatch('"(https?://download%d*%.mediafire%.com/[^"]+)"') do
    table.insert(candidates, lnk)
  end
  for lnk in html:gmatch("'(https?://download%d*%.mediafire%.com/[^']+)'") do
    table.insert(candidates, lnk)
  end
  for lnk in html:gmatch('"direct_download_url"%s*:%s*"([^"]+)"') do
    table.insert(candidates, lnk)
  end

  local link = ""
  for _, l in ipairs(candidates) do
    if #l > #link then link = l end
  end
  if link == "" then return nil, nil, "Direct link tidak ditemukan" end

  local name = url:match("/([^/]+%.apk)") or
               url:match("/([^/]+%.zip)") or
               url:match("/([^/]+%.rar)") or
               url:match("/([^/]+%.exe)")
  if not name then
    name = html:match('og:title[^>]+content=["\']([^"\']+)["\']')
    if name then
      name = trim(name:gsub(" | MediaFire",""):gsub(" %- MediaFire",""))
    end
  end
  if not name or name == "" or name == "MediaFire" then name = "file_mediafire.apk" end
  if not name:match("%.%w+$") then name = name .. ".apk" end

  return name, link, nil
end

-- Folder → list file [{name, url}], err
local function mf_folder(url)
  local key = url:match("mediafire%.com/folder/([%w]+)")
  if not key then return nil, "Folder key tidak ditemukan" end

  local api = "https://www.mediafire.com/api/1.5/folder/get_content.php"
    .. "?folder_key=" .. key
    .. "&content_type=files&response_format=json&version=1.5"

  local json = exec("curl -s '" .. api .. "'")
  local files_block = json:match('"files"%s*:%s*(%b[])')
  if not files_block then return nil, "Folder kosong atau tidak bisa diakses" end

  -- Coba ambil nama folder dari JSON
  local folder_name = json:match('"name"%s*:%s*"([^"]+)"') or "MediaFire Folder"

  local files = {}
  for obj in files_block:gmatch('%b{}') do
    local qk    = obj:match('"quickkey"%s*:%s*"([^"]+)"')
    local fname = obj:match('"filename"%s*:%s*"([^"]+)"')
    if qk and fname then
      table.insert(files, {
        name = fname,
        url  = "https://www.mediafire.com/file/" .. qk .. "/" .. fname .. "/file"
      })
    end
  end

  if #files == 0 then return nil, "Tidak ada file di folder" end
  return files, nil, folder_name
end

-- ════════════════════════════════════════════════════════════
-- ── PIXELDRAIN ──────────────────────────────════════════════
-- ════════════════════════════════════════════════════════════

-- Single file → name, link, err
local function pd_file(url)
  local id = url:match("pixeldrain%.com/u/([%w]+)")
  if not id then return nil, nil, "ID tidak ditemukan" end

  local info = exec("curl -s 'https://pixeldrain.com/api/file/" .. id .. "/info'")
  local name = info:match('"name"%s*:%s*"([^"]+)"') or (id .. ".bin")
  local link = "https://pixeldrain.com/api/file/" .. id .. "?download"

  return name, link, nil
end

-- List → list file [{name, url}], err, title
local function pd_list(url)
  local id = url:match("pixeldrain%.com/l/([%w]+)")
  if not id then return nil, "ID list tidak ditemukan" end

  local json = exec("curl -s 'https://pixeldrain.com/api/list/" .. id .. "'")
  local title = json:match('"title"%s*:%s*"([^"]+)"') or ("PixelDrain List")

  local files_block = json:match('"files"%s*:%s*(%b[])')
  if not files_block then return nil, "List kosong atau tidak bisa diakses" end

  local files = {}
  for obj in files_block:gmatch('%b{}') do
    local fid   = obj:match('"id"%s*:%s*"([^"]+)"')
    local fname = obj:match('"name"%s*:%s*"([^"]+)"')
    if fid and fname then
      table.insert(files, {
        name = fname,
        url  = "https://pixeldrain.com/api/file/" .. fid .. "?download"
      })
    end
  end

  if #files == 0 then return nil, "Tidak ada file di list" end
  return files, nil, title
end

-- ════════════════════════════════════════════════════════════
-- ── Download & Install ──────────────────────────────────────
-- ════════════════════════════════════════════════════════════

local function download_file(name, link, num, total)
  local filepath = DEST .. "/" .. name
  divider()
  p(string.format("  [%d/%d] 📥 " .. B .. "%s" .. NC, num, total, trunc(name, 36)))
  p("")

  local ok = exec_ret(string.format(
    "wget --show-progress -q --user-agent='Mozilla/5.0' -O '%s' '%s'",
    filepath, link))
  p("")

  if ok and file_exists(filepath) then
    p(G .. "  [✓] Selesai — " .. file_size(filepath) .. NC)
    p("")
    return filepath
  else
    p(R .. "  [✗] Download gagal!" .. NC)
    p("")
    os.execute("rm -f '" .. filepath .. "'")
    return nil
  end
end

local function install_apk(filepath, num, total)
  divider()
  if not filepath or not file_exists(filepath) then
    p(string.format("  [%d/%d] " .. R .. "[✗] Dilewati (download gagal)" .. NC, num, total))
    p(""); return false
  end

  local name = filepath:match("([^/]+)$")
  p(string.format("  [%d/%d] 📲 " .. B .. "%s" .. NC, num, total, trunc(name, 36)))
  pr("        Menginstall...\n")

  local out = exec("su -c \"pm install -r '" .. filepath .. "'\"")
  restore_tty()
  if out:lower():match("success") then
    p(G .. "        [✓] Berhasil diinstall" .. NC); p(""); return true
  end

  out = exec("su -c \"pm install -r -d '" .. filepath .. "'\"")
  restore_tty()
  if out:lower():match("success") then
    p(G .. "        [✓] Berhasil diinstall" .. NC); p(""); return true
  end

  p(R .. "        [✗] Gagal: " .. (out:match("[^\n]+$") or "?") .. NC)
  p(""); return false
end

-- ════════════════════════════════════════════════════════════
-- ── Resolve URL → list {name, link} ─────────────────────────
-- ════════════════════════════════════════════════════════════
local function resolve_url(url, idx, total_urls)
  local t = detect_type(url)
  p(string.format(C .. "  [%d/%d]" .. NC .. " Memproses %s (%s)...", idx, total_urls, trunc(url, 30), t))

  if t == "mf_file" then
    local name, link, err = mf_file(url)
    if err then p(R .. "  [✗] " .. err .. NC); p(""); return {} end
    return {{ name=name, link=link }}

  elseif t == "mf_folder" then
    local files, err, label = mf_folder(url)
    if err then p(R .. "  [✗] " .. err .. NC); p(""); return {} end
    local sel = ask_selection(files, label or "MediaFire Folder")
    local out = {}
    for _, i in ipairs(sel) do
      pr("  Resolving: " .. trunc(files[i].name, 32) .. "... ")
      local name, link, ferr = mf_file(files[i].url)
      if ferr then
        p(R .. "[✗] " .. ferr .. NC)
      else
        p(G .. "[✓]" .. NC)
        table.insert(out, {name=name, link=link})
      end
    end
    p("")
    return out

  elseif t == "pd_file" then
    local name, link, err = pd_file(url)
    if err then p(R .. "  [✗] " .. err .. NC); p(""); return {} end
    return {{ name=name, link=link }}

  elseif t == "pd_list" then
    local files, err, title = pd_list(url)
    if err then p(R .. "  [✗] " .. err .. NC); p(""); return {} end
    local sel = ask_selection(files, title or "PixelDrain List")
    local out = {}
    for _, i in ipairs(sel) do
      table.insert(out, {name=files[i].name, link=files[i].url})
    end
    return out

  else
    p(R .. "  [✗] URL tidak dikenali" .. NC); p(""); return {}
  end
end

-- ── Input links ─────────────────────────────────────────────
local function input_links()
  local list = {}
  p("")
  p(C .. B .. "  Masukkan link MediaFire / PixelDrain" .. NC)
  p("  Support: file, folder (MF), list (PD)")
  p("  Ketik 'done' atau Enter kosong jika selesai")
  divider()

  local i = 1
  while true do
    pr(B .. "  Link #" .. i .. ": " .. NC)
    local url = trim(io.read("*l") or "")
    if url == "done" or url == "" then
      if #list == 0 then p(R .. "  Minimal 1 link!" .. NC)
      else break end
    elseif detect_type(url) == "unknown" then
      p(R .. "  [!] Bukan link MediaFire/PixelDrain, skip" .. NC)
    else
      local t = detect_type(url)
      table.insert(list, url)
      p(G .. "  [✓] OK — " .. t .. NC)
      i = i + 1
    end
  end
  p("")
  return list
end

-- ════════════════════════════════════════════════════════════
-- ── MAIN ────────────────════════════════════════════════════
-- ════════════════════════════════════════════════════════════
banner()
check_deps()

local url_list = input_links()

-- Resolve semua URL → queue flat {name, link}
p(B .. "  🔍 Resolving links..." .. NC); p("")
local queue = {}
for i, url in ipairs(url_list) do
  local items = resolve_url(url, i, #url_list)
  for _, item in ipairs(items) do
    table.insert(queue, item)
  end
end

local total = #queue
if total == 0 then
  p(R .. "  Tidak ada file untuk didownload." .. NC); p("")
  restore_tty(); os.exit(0)
end

-- Download
p("")
p(B .. "  📥 Download (" .. total .. " file)..." .. NC); p("")
local dl_paths = {}
for i, item in ipairs(queue) do
  table.insert(dl_paths, download_file(item.name, item.link, i, total))
end

-- Install
p("")
p(B .. "  📲 Install (" .. total .. " file)..." .. NC); p("")
local success, fail = 0, 0
local statuses = {}
for i = 1, total do
  local ok = install_apk(dl_paths[i], i, total)
  if ok then success = success + 1; table.insert(statuses, "OK")
  else        fail    = fail    + 1; table.insert(statuses, "GAGAL") end
end

-- Ringkasan
divider()
p(B .. "  📊 Ringkasan Install:" .. NC); p("")
for i, item in ipairs(queue) do
  if statuses[i] == "OK" then
    p(G .. "  [✓] " .. NC .. trunc(item.name, 34))
  else
    p(R .. "  [✗] " .. NC .. trunc(item.name, 34))
  end
end
p("")
p(G .. "  Berhasil : " .. success .. NC)
p(R .. "  Gagal    : " .. fail    .. NC)
divider(); p("")

restore_tty()
