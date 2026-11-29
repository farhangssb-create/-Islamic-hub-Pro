require "import"
import "android.app.*"
import "android.os.*"
import "android.widget.*"
import "android.view.*"
import "android.content.*"
import "android.graphics.*"
import "android.graphics.drawable.*"
import "android.media.*"
import "android.speech.tts.*"
import "android.net.*"
import "java.net.*"
import "java.io.*"
import "java.util.*"
import "java.text.*"
import "org.json.*"

local APP_NAME = "Islamic Hub Pro"
local CURRENT_VERSION = "3.3"
local VERSION_JSON_URL = "https://raw.githubusercontent.com/farhangssb-create/-Islamic-hub-Pro/main/version.json"
local TELEGRAM_URL = "https://t.me/FarhanTechLab"
local WHATSAPP_NUMBER = "923323424042"

local prefs = service.getSharedPreferences("IslamicHubProPrefs_v3", 0)
local editor = prefs.edit()

-- Saved Preferences
local savedQari = prefs.getString("qari", "ar.alafasy")
local savedTranslator = prefs.getString("translator", "ur.jalandhry")
local savedUrduAudioMode = prefs.getString("urdu_audio_mode", "mp3")
local savedTafseer = prefs.getString("tafseer", "ur-tafsir-ibn-kathir")
local savedPlaybackMode = prefs.getString("playback_mode", "ar_ur")
local savedFontSize = prefs.getInt("font_size", 19)
local savedTheme = prefs.getString("theme", "dark")
local savedCity = prefs.getString("city", "Rajanpur")
local savedCountry = prefs.getString("country", "Pakistan")
local savedAsrSchool = prefs.getInt("asr_school", 1) -- 1 = Hanafi, 0 = Shafi

-- Runtime State
local mediaPlayer = nil
local ttsEngine = nil
local ttsReady = false
local isPlayingAudio = false
local currentSpeed = 1.0
local autoPlayMode = "continuous"
local updateCheckedOnBoot = false
local ttsDoneCallback = nil
local toneGen = nil

local function playTapClickSound()
  pcall(function()
    if toneGen == nil then
      toneGen = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 60)
    end
    toneGen.startTone(ToneGenerator.TONE_PROP_BEEP, 40)
  end)
end

local function playTargetDoneSound()
  pcall(function()
    if toneGen == nil then
      toneGen = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 85)
    end
    toneGen.startTone(ToneGenerator.TONE_PROP_ACK, 200)
  end)
end

local function getColors()
  if savedTheme == "light" then
    return {
      bg = 0xFFF5F7FA,
      card = 0xFFFFFFFF,
      text = 0xFF1A1D21,
      subtext = 0xFF555E68,
      accent = 0xFF0F766E,
      btnText = 0xFFFFFFFF,
      border = 0xFFD0D7DE
    }
  else
    return {
      bg = 0xFF121619,
      card = 0xFF1E2429,
      text = 0xFFF1F5F9,
      subtext = 0xFF94A3B8,
      accent = 0xFF14B8A6,
      btnText = 0xFF0F172A,
      border = 0xFF334155
    }
  end
end

local function showToast(msg)
  Handler(Looper.getMainLooper()).post(Runnable{
    run = function()
      pcall(function()
        Toast.makeText(service, tostring(msg), Toast.LENGTH_SHORT).show()
      end)
    end
  })
end

local function copyToClipboard(text, label)
  pcall(function()
    local cm = service.getSystemService(Context.CLIPBOARD_SERVICE)
    local clip = ClipData.newPlainText(label or "Islamic Hub Pro", tostring(text))
    cm.setPrimaryClip(clip)
    showToast("Copied to clipboard")
  end)
end

local function shareText(text)
  pcall(function()
    local intent = Intent(Intent.ACTION_SEND)
    intent.setType("text/plain")
    intent.putExtra(Intent.EXTRA_TEXT, tostring(text))
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    local chooser = Intent.createChooser(intent, "Share via")
    chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    service.startActivity(chooser)
  end)
end

local function openUrl(urlStr)
  pcall(function()
    local intent = Intent(Intent.ACTION_VIEW, Uri.parse(urlStr))
    intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    service.startActivity(intent)
  end)
end

local function newJieshuoDialog(titleStr)
  local dlg = LuaDialog(service)
  if titleStr and titleStr ~= "" then
    dlg.setTitle(tostring(titleStr))
  end
  return dlg
end

local function stripHtml(str)
  if not str then return "" end
  str = tostring(str)
  str = str:gsub("<br%s*/?>", "\n")
  str = str:gsub("</p>", "\n\n")
  str = str:gsub("<[^>]+>", "")
  str = str:gsub("&nbsp;", " ")
  str = str:gsub("&quot;", "\"")
  str = str:gsub("&amp;", "&")
  str = str:gsub("&lt;", "<")
  str = str:gsub("&gt;", ">")
  str = str:gsub("&#39;", "'")
  str = str:gsub("\n%s*\n%s*\n+", "\n\n")
  return str:match("^%s*(.-)%s*$") or ""
end

local function httpGet(urlStr, callback)
  Thread(Runnable{
    run = function()
      local result = nil
      local errMsg = nil
      local ok, err = pcall(function()
        local url = URL(urlStr)
        local conn = url.openConnection()
        conn.setConnectTimeout(12000)
        conn.setReadTimeout(15000)
        conn.setRequestProperty("User-Agent", "Mozilla/5.0 IslamicHubPro/3.3")
        local code = conn.getResponseCode()
        if code == 200 then
          local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
          local sb = StringBuilder()
          local line = reader.readLine()
          while line ~= nil do
            sb.append(line).append("\n")
            line = reader.readLine()
          end
          reader.close()
          result = sb.toString()
        else
          errMsg = "HTTP Error: " .. tostring(code)
        end
        conn.disconnect()
      end)
      if not ok then
        errMsg = tostring(err)
      end
      Handler(Looper.getMainLooper()).post(Runnable{
        run = function()
          callback(result, errMsg)
        end
      })
    end
  }).start()
end

-- Audio & TTS Engine
local function stopAllAudio()
  isPlayingAudio = false
  ttsDoneCallback = nil
  if mediaPlayer ~= nil then
    pcall(function()
      if mediaPlayer.isPlaying() then
        mediaPlayer.stop()
      end
      mediaPlayer.reset()
      mediaPlayer.release()
    end)
    mediaPlayer = nil
  end
  if ttsEngine ~= nil then
    pcall(function()
      ttsEngine.stop()
    end)
  end
end

local function initTTS(onReady)
  if ttsEngine ~= nil and ttsReady then
    if onReady then onReady() end
    return
  end
  pcall(function()
    ttsEngine = TextToSpeech(service, TextToSpeech.OnInitListener{
      onInit = function(status)
        if status == TextToSpeech.SUCCESS then
          ttsReady = true
          pcall(function()
            ttsEngine.setLanguage(Locale("ur", "PK"))
            ttsEngine.setOnUtteranceCompletedListener(TextToSpeech.OnUtteranceCompletedListener{
              onUtteranceCompleted = function(uttId)
                Handler(Looper.getMainLooper()).post(Runnable{
                  run = function()
                    isPlayingAudio = false
                    local cb = ttsDoneCallback
                    ttsDoneCallback = nil
                    if cb then cb() end
                  end
                })
              end
            })
          end)
          if onReady then onReady() end
        else
          ttsReady = false
          showToast("Urdu TTS engine not available on this device")
        end
      end
    })
  end)
end

local function speakUrduTTS(text, onComplete)
  stopAllAudio()
  initTTS(function()
    if not ttsReady then return end
    isPlayingAudio = true
    ttsDoneCallback = onComplete
    pcall(function()
      ttsEngine.setLanguage(Locale("ur", "PK"))
      ttsEngine.setSpeechRate(currentSpeed)
      local map = HashMap()
      map.put(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, "islamic_hub_utt")
      ttsEngine.speak(tostring(text), TextToSpeech.QUEUE_FLUSH, map)
    end)
  end)
end

local function playAudioUrl(urlStr, onComplete, onError)
  stopAllAudio()
  isPlayingAudio = true
  Thread(Runnable{
    run = function()
      local ok, err = pcall(function()
        local mp = MediaPlayer()
        mediaPlayer = mp
        mp.setAudioStreamType(AudioManager.STREAM_MUSIC)
        mp.setDataSource(urlStr)
        mp.setOnPreparedListener(MediaPlayer.OnPreparedListener{
          onPrepared = function(player)
            pcall(function()
              if Build.VERSION.SDK_INT >= 23 then
                local sp = player.getPlaybackParams()
                sp.setSpeed(currentSpeed)
                player.setPlaybackParams(sp)
              end
            end)
            player.start()
          end
        })
        mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{
          onCompletion = function(player)
            isPlayingAudio = false
            if onComplete then
              Handler(Looper.getMainLooper()).post(Runnable{ run = onComplete })
            end
          end
        })
        mp.setOnErrorListener(MediaPlayer.OnErrorListener{
          onError = function(player, what, extra)
            isPlayingAudio = false
            if onError then
              Handler(Looper.getMainLooper()).post(Runnable{ run = onError })
            end
            return true
          end
        })
        mp.prepareAsync()
      end)
      if not ok then
        isPlayingAudio = false
        if onError then
          Handler(Looper.getMainLooper()).post(Runnable{ run = onError })
        end
      end
    end
  }).start()
end

-- Smart Jieshuo Plugin Path Detection
local function findScriptFilePath()
  local candidatePaths = {}
  local ok, info = pcall(function() return debug.getinfo(1, "S") end)
  if ok and info and info.source then
    local src = info.source
    if src:sub(1, 1) == "@" then
      src = src:sub(2)
    end
    if src:sub(1, 1) == "/" then
      table.insert(candidatePaths, src)
    end
  end

  local baseDirs = {
    "/storage/emulated/0/解说/Plugins",
    "/storage/emulated/0/Jieshuo/Plugins",
    "/storage/emulated/0/Android/data/com.nirenr.talkman/files/Plugins",
    "/sdcard/解说/Plugins",
    "/sdcard/Jieshuo/Plugins"
  }
  local fileNames = {
    "main.lua",
    "init.lua",
    "Islamic Hub Pro.lua",
    "Islamic_Hub_Pro.lua",
    "islamic_hub_pro.lua"
  }

  for _, dir in ipairs(baseDirs) do
    for _, fname in ipairs(fileNames) do
      table.insert(candidatePaths, dir .. "/" .. fname)
    end
    pcall(function()
      local folder = File(dir)
      if folder.exists() and folder.isDirectory() then
        local list = folder.listFiles()
        if list ~= nil then
          for i = 0, list.length - 1 do
            local sub = list[i]
            if sub.isDirectory() then
              for _, fname in ipairs(fileNames) do
                table.insert(candidatePaths, sub.getAbsolutePath() .. "/" .. fname)
              end
            end
          end
        end
      end
    end)
  end

  for _, path in ipairs(candidatePaths) do
    local f = File(path)
    if f.exists() and f.isFile() and f.canWrite() then
      local valid = false
      pcall(function()
        local br = BufferedReader(FileReader(f))
        for i = 1, 25 do
          local line = br.readLine()
          if line == nil then break end
          if line:find("Islamic Hub Pro", 1, true) then
            valid = true
            break
          end
        end
        br.close()
      end)
      if valid then
        return path
      end
    end
  end
  return nil
end

local function compareVersions(v1, v2)
  local function split(v)
    local t = {}
    for num in tostring(v):gmatch("%d+") do
      table.insert(t, tonumber(num))
    end
    return t
  end
  local a, b = split(v1), split(v2)
  local len = math.max(#a, #b)
  for i = 1, len do
    local n1 = a[i] or 0
    local n2 = b[i] or 0
    if n1 > n2 then return 1 end
    if n1 < n2 then return -1 end
  end
  return 0
end

local function showUpdateDialog(remoteVersion, downloadUrl, releaseNotes)
  local c = getColors()
  local dlg = newJieshuoDialog("")
  local root = LinearLayout(service)
  root.setOrientation(LinearLayout.VERTICAL)
  root.setBackgroundColor(c.bg)
  root.setPadding(30, 30, 30, 30)

  local titleTv = TextView(service)
  titleTv.setText("Update Available: v" .. tostring(remoteVersion))
  titleTv.setTextSize(19)
  titleTv.setTypeface(nil, Typeface.BOLD)
  titleTv.setTextColor(c.accent)
  titleTv.setPadding(0, 0, 0, 10)
  root.addView(titleTv)

  local sub = TextView(service)
  sub.setText("Current Version: v" .. CURRENT_VERSION .. "\n\nWhat's New:")
  sub.setTextSize(15)
  sub.setTextColor(c.subtext)
  sub.setPadding(0, 0, 0, 10)
  root.addView(sub)

  local scroll = ScrollView(service)
  local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 420)
  scroll.setLayoutParams(lp)
  scroll.setBackgroundColor(c.card)
  scroll.setPadding(20, 20, 20, 20)

  local notesTv = TextView(service)
  notesTv.setText(tostring(releaseNotes or "Bug fixes and improvements."))
  notesTv.setTextSize(15)
  notesTv.setTextColor(c.text)
  scroll.addView(notesTv)
  root.addView(scroll)

  local btnUpdate = Button(service)
  btnUpdate.setText("Update Now")
  btnUpdate.setAllCaps(false)
  btnUpdate.setBackgroundColor(c.accent)
  btnUpdate.setTextColor(c.btnText)

  local btnLater = Button(service)
  btnLater.setText("Later")
  btnLater.setAllCaps(false)
  btnLater.setBackgroundColor(c.card)
  btnLater.setTextColor(c.text)

  btnUpdate.setOnClickListener(View.OnClickListener{
    onClick = function()
      btnUpdate.setEnabled(false)
      btnUpdate.setText("Downloading...")
      httpGet(downloadUrl, function(codeData, err)
        if codeData and #codeData > 200 then
          local targetPath = findScriptFilePath()
          if targetPath then
            local wrote = pcall(function()
              local fw = OutputStreamWriter(FileOutputStream(targetPath, false), "UTF-8")
              fw.write(codeData)
              fw.flush()
              fw.close()
            end)
            if wrote then
              dlg.dismiss()
              local okDlg = newJieshuoDialog("Update Successful")
              okDlg.setMessage("Islamic Hub Pro has been updated to Version " .. tostring(remoteVersion) .. " directly at:\n" .. targetPath .. "\n\nPlease reopen the plugin to apply changes.")
              okDlg.setPositiveButton("OK", nil)
              okDlg.show()
              return
            end
          end
          copyToClipboard(codeData, "Islamic Hub Pro v" .. tostring(remoteVersion))
          dlg.dismiss()
          local clipDlg = newJieshuoDialog("Update Downloaded")
          clipDlg.setMessage("Could not locate plugin path automatically. The v" .. tostring(remoteVersion) .. " code has been copied to your clipboard. Please paste it into main.lua.")
          clipDlg.setPositiveButton("OK", nil)
          clipDlg.show()
        else
          btnUpdate.setEnabled(true)
          btnUpdate.setText("Update Now")
          showToast("Download failed: " .. tostring(err))
        end
      end)
    end
  })

  btnLater.setOnClickListener(View.OnClickListener{
    onClick = function() dlg.dismiss() end
  })

  root.addView(btnUpdate)
  root.addView(btnLater)
  dlg.setView(root)
  dlg.show()
end

local function checkForUpdates(manual)
  if manual then
    showToast("Checking for updates...")
  end
  httpGet(VERSION_JSON_URL .. "?t=" .. tostring(System.currentTimeMillis()), function(body, err)
    if not body then
      if manual then showToast("Unable to check updates: " .. tostring(err)) end
      return
    end
    local ok, json = pcall(function() return JSONObject(body) end)
    if not ok or not json then
      if manual then showToast("Invalid update metadata") end
      return
    end
    local remoteVer = json.optString("version", CURRENT_VERSION)
    local dlUrl = json.optString("url", "")
    local notes = json.optString("notes", "")
    if compareVersions(remoteVer, CURRENT_VERSION) > 0 and dlUrl ~= "" then
      showUpdateDialog(remoteVer, dlUrl, notes)
    elseif manual then
      showToast("You are already using the latest version (Version " .. CURRENT_VERSION .. ")")
    end
  end)
end

-- Bookmarks System
local function getBookmarks()
  local raw = prefs.getString("bookmarks_json", "[]")
  local ok, arr = pcall(function() return JSONArray(raw) end)
  if ok and arr then return arr end
  return JSONArray()
end

local function saveBookmark(title, content, category)
  local arr = getBookmarks()
  local obj = JSONObject()
  obj.put("title", tostring(title))
  obj.put("content", tostring(content))
  obj.put("category", tostring(category or "General"))
  arr.put(obj)
  editor.putString("bookmarks_json", arr.toString()).apply()
  showToast("Saved to Bookmarks")
end

local function removeBookmarkAt(indexZeroBased)
  local arr = getBookmarks()
  local newArr = JSONArray()
  for i = 0, arr.length() - 1 do
    if i ~= indexZeroBased then
      newArr.put(arr.getJSONObject(i))
    end
  end
  editor.putString("bookmarks_json", newArr.toString()).apply()
end

-- UI Helpers
local function createStyledButton(text, bgColor, textColor)
  local btn = Button(service)
  btn.setText(text)
  btn.setAllCaps(false)
  btn.setTextSize(16)
  btn.setTextColor(textColor)
  local gd = GradientDrawable()
  gd.setColor(bgColor)
  gd.setCornerRadius(14)
  btn.setBackground(gd)
  local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
  lp.setMargins(0, 8, 0, 8)
  btn.setLayoutParams(lp)
  btn.setPadding(22, 20, 22, 20)
  return btn
end

local function createCardContainer(c)
  local layout = LinearLayout(service)
  layout.setOrientation(LinearLayout.VERTICAL)
  local gd = GradientDrawable()
  gd.setColor(c.card)
  gd.setCornerRadius(16)
  gd.setStroke(2, c.border)
  layout.setBackground(gd)
  local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
  lp.setMargins(0, 10, 0, 10)
  layout.setLayoutParams(lp)
  layout.setPadding(22, 22, 22, 22)
  return layout
end

-- Go Back First, Heading Second Overlay Dialog
local function showOverlayDialog(titleText, buildContentFn, onDismissFn)
  local c = getColors()
  local dlg = newJieshuoDialog("")
  local root = LinearLayout(service)
  root.setOrientation(LinearLayout.VERTICAL)
  root.setBackgroundColor(c.bg)
  root.setPadding(24, 24, 24, 24)

  -- First Focus: Go Back Button
  local btnBack = createStyledButton("Go Back", c.accent, c.btnText)
  btnBack.setOnClickListener(View.OnClickListener{
    onClick = function()
      stopAllAudio()
      dlg.dismiss()
    end
  })
  root.addView(btnBack)

  -- Second Focus: Screen Heading
  if titleText and titleText ~= "" then
    local tvHeading = TextView(service)
    tvHeading.setText(tostring(titleText))
    tvHeading.setTextSize(19)
    tvHeading.setTypeface(nil, Typeface.BOLD)
    tvHeading.setTextColor(c.accent)
    tvHeading.setPadding(4, 10, 4, 14)
    root.addView(tvHeading)
  end

  local scroll = ScrollView(service)
  local slp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1)
  scroll.setLayoutParams(slp)

  local body = LinearLayout(service)
  body.setOrientation(LinearLayout.VERTICAL)
  buildContentFn(body, c, dlg)
  scroll.addView(body)
  root.addView(scroll)

  dlg.setOnDismissListener(DialogInterface.OnDismissListener{
    onDismiss = function()
      stopAllAudio()
      if onDismissFn then onDismissFn() end
    end
  })

  dlg.setView(root)
  dlg.show()
  return dlg
end

local function showRetryDialog(titleText, errorMessage, retryFn)
  showOverlayDialog(titleText, function(body, c, dlg)
    local card = createCardContainer(c)
    local tvErr = TextView(service)
    tvErr.setText(tostring(errorMessage))
    tvErr.setTextColor(c.text)
    tvErr.setTextSize(savedFontSize)
    card.addView(tvErr)
    body.addView(card)

    local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
    btnRetry.setOnClickListener(View.OnClickListener{
      onClick = function()
        dlg.dismiss()
        if retryFn then retryFn() end
      end
    })
    body.addView(btnRetry)
  end)
end

local SURAH_NAMES = {
  "1. Al-Fatihah", "2. Al-Baqarah", "3. Aal-E-Imran", "4. An-Nisa", "5. Al-Ma'idah",
  "6. Al-An'am", "7. Al-A'raf", "8. Al-Anfal", "9. At-Tawbah", "10. Yunus",
  "11. Hud", "12. Yusuf", "13. Ar-Ra'd", "14. Ibrahim", "15. Al-Hijr",
  "16. An-Nahl", "17. Al-Isra", "18. Al-Kahf", "19. Maryam", "20. Ta-Ha",
  "21. Al-Anbiya", "22. Al-Hajj", "23. Al-Mu'minun", "24. An-Nur", "25. Al-Furqan",
  "26. Ash-Shu'ara", "27. An-Naml", "28. Al-Qasas", "29. Al-Ankabut", "30. Ar-Rum",
  "31. Luqman", "32. As-Sajdah", "33. Al-Ahzab", "34. Saba", "35. Fatir",
  "36. Ya-Sin", "37. As-Saffat", "38. Sad", "39. Az-Zumar", "40. Ghafir",
  "41. Fussilat", "42. Ash-Shura", "43. Az-Zukhruf", "44. Ad-Dukhan", "45. Al-Jathiyah",
  "46. Al-Ahqaf", "47. Muhammad", "48. Al-Fath", "49. Al-Hujurat", "50. Qaf",
  "51. Adh-Dhariyat", "52. At-Tur", "53. An-Najm", "54. Al-Qamar", "55. Ar-Rahman",
  "56. Al-Waqi'ah", "57. Al-Hadid", "58. Al-Mujadila", "59. Al-Hashr", "60. Al-Mumtahanah",
  "61. As-Saff", "62. Al-Jumu'ah", "63. Al-Munafiqun", "64. At-Taghabun", "65. At-Talaq",
  "66. At-Tahrim", "67. Al-Mulk", "68. Al-Qalam", "69. Al-Haqqah", "70. Al-Ma'arij",
  "71. Nuh", "72. Al-Jinn", "73. Al-Muzzammil", "74. Al-Muddaththir", "75. Al-Qiyamah",
  "76. Al-Insan", "77. Al-Mursalat", "78. An-Naba", "79. An-Nazi'at", "80. Abasa",
  "81. At-Takwir", "82. Al-Infitar", "83. Al-Mutaffifin", "84. Al-Inshiqaq", "85. Al-Buruj",
  "86. At-Tariq", "87. Al-A'la", "88. Al-Ghashiyah", "89. Al-Fajr", "90. Al-Balad",
  "91. Ash-Shams", "92. Al-Layl", "93. Ad-Duhaa", "94. Ash-Sharh", "95. At-Tin",
  "96. Al-Alaq", "97. Al-Qadr", "98. Al-Bayyinah", "99. Az-Zalzalah", "100. Al-Adiyat",
  "101. Al-Qari'ah", "102. At-Takathur", "103. Al-Asr", "104. Al-Humazah", "105. Al-Fil",
  "106. Quraysh", "107. Al-Ma'un", "108. Al-Kawthar", "109. Al-Kafirun", "110. An-Nasr",
  "111. Al-Masad", "112. Al-Ikhlas", "113. Al-Falaq", "114. An-Nas"
}

-- Reliable Tafseer Viewer with CDN + Fallback + Retry
local function openTafseerDialog(surahNum, ayahNum, surahName)
  local verseKey = tostring(surahNum) .. ":" .. tostring(ayahNum)
  showOverlayDialog("Tafseer - " .. surahName .. " (" .. verseKey .. ")", function(body, c)
    local statusTv = TextView(service)
    statusTv.setText("Loading Tafseer...")
    statusTv.setTextSize(savedFontSize)
    statusTv.setTextColor(c.text)
    body.addView(statusTv)

    local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
    btnRetry.setVisibility(View.GONE)
    body.addView(btnRetry)

    local btnCopy = createStyledButton("Copy Tafseer", c.accent, c.btnText)
    btnCopy.setVisibility(View.GONE)
    body.addView(btnCopy)

    local loadTafseer
    loadTafseer = function()
      btnRetry.setVisibility(View.GONE)
      btnCopy.setVisibility(View.GONE)
      statusTv.setText("Loading Tafseer...")

      local primarySlug = savedTafseer
      if not primarySlug:find("^ur%-") then
        primarySlug = "ur-tafsir-ibn-kathir"
      end

      local primaryUrl = "https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@main/tafsir/" .. primarySlug .. "/" .. tostring(surahNum) .. "/" .. tostring(ayahNum) .. ".json"
      httpGet(primaryUrl, function(res, err)
        if res then
          local ok, obj = pcall(function() return JSONObject(res) end)
          if ok and obj and obj.has("text") then
            local cleanText = stripHtml(obj.optString("text", ""))
            if cleanText ~= "" then
              statusTv.setText(cleanText)
              btnCopy.setVisibility(View.VISIBLE)
              btnCopy.setOnClickListener(View.OnClickListener{
                onClick = function() copyToClipboard(cleanText, "Tafseer") end
              })
              return
            end
          end
        end

        -- Fallback to Tafsir Ibn Kathir Urdu if selected tafseer is missing for this Ayah
        local fallbackUrl = "https://cdn.jsdelivr.net/gh/spa5k/tafsir_api@main/tafsir/ur-tafsir-ibn-kathir/" .. tostring(surahNum) .. "/" .. tostring(ayahNum) .. ".json"
        httpGet(fallbackUrl, function(fbRes)
          if fbRes then
            local ok2, obj2 = pcall(function() return JSONObject(fbRes) end)
            if ok2 and obj2 and obj2.has("text") then
              local cleanFb = stripHtml(obj2.optString("text", ""))
              if cleanFb ~= "" then
                statusTv.setText(cleanFb)
                btnCopy.setVisibility(View.VISIBLE)
                btnCopy.setOnClickListener(View.OnClickListener{
                  onClick = function() copyToClipboard(cleanFb, "Tafseer") end
                })
                return
              end
            end
          end

          statusTv.setText("Tafseer could not be loaded. Please check your internet connection.")
          btnRetry.setVisibility(View.VISIBLE)
        end)
      end)
    end

    btnRetry.setOnClickListener(View.OnClickListener{
      onClick = function() loadTafseer() end
    })

    loadTafseer()
  end)
end

-- Quran Reader (with Resume Saving)
local function openQuranReader(titleLabel, ayahsList, startIndex, resumeMeta)
  local currentIndex = startIndex or 1
  local showingTranslation = false

  showOverlayDialog(titleLabel, function(body, c)
    local audioCard = createCardContainer(c)
    local audioStatus = TextView(service)
    audioStatus.setText("Audio Ready")
    audioStatus.setTextColor(c.subtext)
    audioStatus.setTextSize(14)
    audioCard.addView(audioStatus)

    local btnPlay = createStyledButton("Play Tilawat & Translation", c.accent, c.btnText)
    local btnStop = createStyledButton("Stop Audio", c.bg, c.text)
    local btnSpeed = createStyledButton("Playback Speed: " .. tostring(currentSpeed) .. "x", c.bg, c.text)
    local btnMode = createStyledButton("Auto-Play Mode: Continuous", c.bg, c.text)
    local btnJump = createStyledButton("Go to Ayat (" .. currentIndex .. "/" .. #ayahsList .. ")", c.bg, c.text)

    audioCard.addView(btnPlay)
    audioCard.addView(btnStop)
    audioCard.addView(btnSpeed)
    audioCard.addView(btnMode)
    audioCard.addView(btnJump)
    body.addView(audioCard)

    local card = createCardContainer(c)
    local tvMeta = TextView(service)
    tvMeta.setTextSize(15)
    tvMeta.setTextColor(c.accent)
    tvMeta.setTypeface(nil, Typeface.BOLD)
    card.addView(tvMeta)

    local tvContent = TextView(service)
    tvContent.setTextSize(savedFontSize + 2)
    tvContent.setTextColor(c.text)
    tvContent.setPadding(0, 16, 0, 16)
    card.addView(tvContent)

    local btnSwipeLang = createStyledButton("Switch to Urdu Translation", c.bg, c.text)
    card.addView(btnSwipeLang)

    local btnTafseer = createStyledButton("View Tafseer", c.accent, c.btnText)
    if savedPlaybackMode ~= "ar_ur_tafseer" then
      btnTafseer.setVisibility(View.GONE)
    end
    card.addView(btnTafseer)
    body.addView(card)

    local btnPrev = createStyledButton("Previous Ayah", c.card, c.text)
    local btnNext = createStyledButton("Next Ayah", c.accent, c.btnText)
    local btnCopy = createStyledButton("Copy Ayah", c.card, c.text)
    local btnShare = createStyledButton("Share Ayah", c.card, c.text)
    local btnBookmark = createStyledButton("Save to Bookmarks", c.card, c.text)

    body.addView(btnPrev)
    body.addView(btnNext)
    body.addView(btnCopy)
    body.addView(btnShare)
    body.addView(btnBookmark)

    local function updateView()
      local item = ayahsList[currentIndex]
      if not item then return end
      btnJump.setText("Go to Ayat (" .. currentIndex .. "/" .. #ayahsList .. ")")
      tvMeta.setText(item.surahName .. " | Ayah " .. tostring(item.numberInSurah) .. " (Global #" .. tostring(item.number) .. ")")
      if showingTranslation then
        tvContent.setText(item.urdu)
        btnSwipeLang.setText("Switch to Arabic Text")
      else
        tvContent.setText(item.arabic)
        btnSwipeLang.setText("Switch to Urdu Translation")
      end

      -- Save Resume State
      if resumeMeta and resumeMeta.kind == "juz" then
        editor.putString("quran_resume_kind", "juz")
          .putInt("quran_resume_id", resumeMeta.id)
          .putInt("quran_resume_index", currentIndex)
          .putString("quran_resume_label", "Para " .. tostring(resumeMeta.id) .. " - " .. item.surahName .. " (Ayah " .. tostring(item.numberInSurah) .. ")")
          .apply()
      else
        editor.putString("quran_resume_kind", "surah")
          .putInt("quran_resume_id", item.surahNum)
          .putInt("quran_resume_index", currentIndex)
          .putString("quran_resume_label", item.surahName .. " - Ayah " .. tostring(item.numberInSurah))
          .apply()
      end
    end

    local playCurrentAyah
    playCurrentAyah = function()
      local item = ayahsList[currentIndex]
      if not item then return end
      showingTranslation = false
      updateView()
      audioStatus.setText("Playing Arabic Tilawat...")
      local arUrl = "https://cdn.islamic.network/quran/audio/128/" .. savedQari .. "/" .. tostring(item.number) .. ".mp3"

      local function afterAyahDone()
        if autoPlayMode == "repeat" then
          playCurrentAyah()
        elseif autoPlayMode == "continuous" then
          if currentIndex < #ayahsList then
            currentIndex = currentIndex + 1
            playCurrentAyah()
          else
            audioStatus.setText("Surah / Section Completed")
          end
        else
          audioStatus.setText("Stopped after Ayah")
        end
      end

      playAudioUrl(arUrl, function()
        if savedPlaybackMode == "ar_ur" or savedPlaybackMode == "ar_ur_tafseer" then
          showingTranslation = true
          updateView()
          -- Human MP3 is only available for Jalandhry; use Urdu TTS for other translators or if TTS mode is selected
          if savedUrduAudioMode == "tts" or savedTranslator ~= "ur.jalandhry" then
            audioStatus.setText("Speaking Selected Urdu Translation (TTS)...")
            speakUrduTTS(item.urdu, afterAyahDone)
          else
            audioStatus.setText("Playing Urdu Translation (Human Voice)...")
            local urUrl = "https://cdn.islamic.network/quran/audio/64/ur.khan/" .. tostring(item.number) .. ".mp3"
            playAudioUrl(urUrl, afterAyahDone, function()
              speakUrduTTS(item.urdu, afterAyahDone)
            end)
          end
        else
          afterAyahDone()
        end
      end, function()
        audioStatus.setText("Audio stream error")
      end)
    end

    btnSwipeLang.setOnClickListener(View.OnClickListener{
      onClick = function()
        showingTranslation = not showingTranslation
        updateView()
      end
    })

    btnTafseer.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          stopAllAudio()
          openTafseerDialog(item.surahNum, item.numberInSurah, item.surahName)
        end
      end
    })

    btnPlay.setOnClickListener(View.OnClickListener{
      onClick = function() playCurrentAyah() end
    })

    btnStop.setOnClickListener(View.OnClickListener{
      onClick = function()
        stopAllAudio()
        audioStatus.setText("Audio Stopped")
      end
    })

    btnSpeed.setOnClickListener(View.OnClickListener{
      onClick = function()
        local speeds = {0.75, 1.0, 1.25, 1.5, 2.0}
        local nextSp = 1.0
        for i, s in ipairs(speeds) do
          if math.abs(s - currentSpeed) < 0.05 then
            nextSp = speeds[(i % #speeds) + 1]
            break
          end
        end
        currentSpeed = nextSp
        btnSpeed.setText("Playback Speed: " .. tostring(currentSpeed) .. "x")
        pcall(function()
          if mediaPlayer ~= nil and mediaPlayer.isPlaying() and Build.VERSION.SDK_INT >= 23 then
            local sp = mediaPlayer.getPlaybackParams()
            sp.setSpeed(currentSpeed)
            mediaPlayer.setPlaybackParams(sp)
          end
        end)
      end
    })

    btnMode.setOnClickListener(View.OnClickListener{
      onClick = function()
        if autoPlayMode == "continuous" then
          autoPlayMode = "repeat"
          btnMode.setText("Auto-Play Mode: Repeat Ayah")
        elseif autoPlayMode == "repeat" then
          autoPlayMode = "stop"
          btnMode.setText("Auto-Play Mode: Stop After Ayah")
        else
          autoPlayMode = "continuous"
          btnMode.setText("Auto-Play Mode: Continuous")
        end
      end
    })

    btnJump.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(service)
        input.setHint("Enter Ayah number (1 - " .. #ayahsList .. ")")
        input.setInputType(2)
        local jDlg = newJieshuoDialog("Go to Ayat")
        jDlg.setView(input)
        jDlg.setPositiveButton("Go", DialogInterface.OnClickListener{
          onClick = function()
            local num = tonumber(input.getText().toString())
            if num and num >= 1 and num <= #ayahsList then
              stopAllAudio()
              currentIndex = math.floor(num)
              showingTranslation = false
              updateView()
            else
              showToast("Invalid Ayah number")
            end
          end
        })
        jDlg.setNegativeButton("Cancel", nil)
        jDlg.show()
      end
    })

    btnPrev.setOnClickListener(View.OnClickListener{
      onClick = function()
        if currentIndex > 1 then
          stopAllAudio()
          currentIndex = currentIndex - 1
          showingTranslation = false
          updateView()
        else
          showToast("First Ayah")
        end
      end
    })

    btnNext.setOnClickListener(View.OnClickListener{
      onClick = function()
        if currentIndex < #ayahsList then
          stopAllAudio()
          currentIndex = currentIndex + 1
          showingTranslation = false
          updateView()
        else
          showToast("Last Ayah")
        end
      end
    })

    btnCopy.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          copyToClipboard(item.surahName .. " (" .. item.numberInSurah .. ")\n" .. item.arabic .. "\n" .. item.urdu)
        end
      end
    })

    btnShare.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          shareText(item.surahName .. " (" .. item.numberInSurah .. ")\n\n" .. item.arabic .. "\n\n" .. item.urdu .. "\n\nShared via Islamic Hub Pro")
        end
      end
    })

    btnBookmark.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          saveBookmark(item.surahName .. " - Ayah " .. item.numberInSurah, item.arabic .. "\n\n" .. item.urdu, "Quran")
        end
      end
    })

    updateView()
  end)
end

local function fetchSurahAndOpen(surahNum, startAyah)
  showToast("Loading Surah...")
  local url = "https://api.alquran.cloud/v1/surah/" .. tostring(surahNum) .. "/editions/quran-uthmani," .. savedTranslator
  httpGet(url, function(res, err)
    if not res then
      showRetryDialog("Surah Load Error", "Network error while loading Surah: " .. tostring(err), function()
        fetchSurahAndOpen(surahNum, startAyah)
      end)
      return
    end
    local ok, json = pcall(function() return JSONObject(res) end)
    if not ok or not json or not json.has("data") then
      showRetryDialog("Surah Load Error", "Failed to parse Surah data.", function()
        fetchSurahAndOpen(surahNum, startAyah)
      end)
      return
    end
    local dataArr = json.getJSONArray("data")
    local arEd = dataArr.getJSONObject(0)
    local urEd = dataArr.getJSONObject(1)
    local arAyahs = arEd.getJSONArray("ayahs")
    local urAyahs = urEd.getJSONArray("ayahs")
    local sName = SURAH_NAMES[surahNum] or ("Surah " .. tostring(surahNum))
    local list = {}
    for i = 0, arAyahs.length() - 1 do
      local a = arAyahs.getJSONObject(i)
      local u = urAyahs.getJSONObject(i)
      table.insert(list, {
        number = a.getInt("number"),
        numberInSurah = a.getInt("numberInSurah"),
        surahNum = surahNum,
        surahName = sName,
        arabic = a.getString("text"),
        urdu = u.getString("text")
      })
    end
    openQuranReader(sName, list, startAyah or 1, {kind = "surah", id = surahNum})
  end)
end

local function fetchJuzAndOpen(juzNum, startIndex)
  showToast("Loading Para " .. tostring(juzNum) .. "...")
  local arUrl = "https://api.alquran.cloud/v1/juz/" .. tostring(juzNum) .. "/quran-uthmani"
  local urUrl = "https://api.alquran.cloud/v1/juz/" .. tostring(juzNum) .. "/" .. savedTranslator
  httpGet(arUrl, function(arRes, err)
    if not arRes then
      showRetryDialog("Para Load Error", "Network error while loading Para: " .. tostring(err), function()
        fetchJuzAndOpen(juzNum, startIndex)
      end)
      return
    end
    httpGet(urUrl, function(urRes, err2)
      if not urRes then
        showRetryDialog("Para Load Error", "Translation load error: " .. tostring(err2), function()
          fetchJuzAndOpen(juzNum, startIndex)
        end)
        return
      end
      local ok1, j1 = pcall(function() return JSONObject(arRes) end)
      local ok2, j2 = pcall(function() return JSONObject(urRes) end)
      if not ok1 or not ok2 then
        showRetryDialog("Para Load Error", "Error parsing Para data.", function()
          fetchJuzAndOpen(juzNum, startIndex)
        end)
        return
      end
      local arAyahs = j1.getJSONObject("data").getJSONArray("ayahs")
      local urAyahs = j2.getJSONObject("data").getJSONArray("ayahs")
      local list = {}
      for i = 0, arAyahs.length() - 1 do
        local a = arAyahs.getJSONObject(i)
        local u = urAyahs.getJSONObject(i)
        local sObj = a.getJSONObject("surah")
        local sNum = sObj.getInt("number")
        table.insert(list, {
          number = a.getInt("number"),
          numberInSurah = a.getInt("numberInSurah"),
          surahNum = sNum,
          surahName = SURAH_NAMES[sNum] or sObj.getString("englishName"),
          arabic = a.getString("text"),
          urdu = u.getString("text")
        })
      end
      openQuranReader("Para / Juz " .. tostring(juzNum), list, startIndex or 1, {kind = "juz", id = juzNum})
    end)
  end)
end

-- Holy Quran Section (with Direct Resume Button)
local function openHolyQuranMenu()
  showOverlayDialog("Holy Quran", function(body, c)
    local resumeLabel = prefs.getString("quran_resume_label", "")
    local resumeKind = prefs.getString("quran_resume_kind", "")
    local resumeId = prefs.getInt("quran_resume_id", 0)
    local resumeIdx = prefs.getInt("quran_resume_index", 1)

    if resumeLabel ~= "" and resumeId > 0 then
      local btnResume = createStyledButton("Resume: " .. resumeLabel, c.accent, c.btnText)
      btnResume.setOnClickListener(View.OnClickListener{
        onClick = function()
          if resumeKind == "juz" then
            fetchJuzAndOpen(resumeId, resumeIdx)
          else
            fetchSurahAndOpen(resumeId, resumeIdx)
          end
        end
      })
      body.addView(btnResume)
    end

    local lblQari = TextView(service)
    lblQari.setText("\nSelect Qari (Reciter):")
    lblQari.setTextColor(c.text)
    body.addView(lblQari)

    local qariIds = {"ar.alafasy", "ar.abdulbasitmurattal", "ar.abdulsamad", "ar.husary", "ar.minshawi", "ar.saoodshuraym", "ar.mahermuaiqly", "ar.ahmedajamy"}
    local qariNames = {"Mishary Rashid Alafasy", "Abdul Basit (Murattal)", "Abdul Basit (Mujawwad)", "Mahmoud Khalil Al-Husary", "Mohamed Siddiq Al-Minshawi", "Saud Al-Shuraim", "Maher Al-Muaiqly", "Ahmed Al-Ajmy"}
    local spQari = Spinner(service)
    spQari.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, qariNames))
    for i, id in ipairs(qariIds) do
      if id == savedQari then spQari.setSelection(i - 1) end
    end
    spQari.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
      onItemSelected = function(parent, view, pos, id)
        savedQari = qariIds[pos + 1]
        editor.putString("qari", savedQari).apply()
      end,
      onNothingSelected = function() end
    })
    body.addView(spQari)

    local lblSurah = TextView(service)
    lblSurah.setText("\nSelect Surah:")
    lblSurah.setTextColor(c.text)
    body.addView(lblSurah)

    local spSurah = Spinner(service)
    spSurah.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, SURAH_NAMES))
    body.addView(spSurah)

    local btnOpenSurah = createStyledButton("Open Selected Surah", c.accent, c.btnText)
    btnOpenSurah.setOnClickListener(View.OnClickListener{
      onClick = function()
        fetchSurahAndOpen(spSurah.getSelectedItemPosition() + 1, 1)
      end
    })
    body.addView(btnOpenSurah)

    local lblPara = TextView(service)
    lblPara.setText("\nSelect Para (Juz 1 - 30):")
    lblPara.setTextColor(c.text)
    body.addView(lblPara)

    local paraList = {}
    for i = 1, 30 do table.insert(paraList, "Para / Juz " .. tostring(i)) end
    local spPara = Spinner(service)
    spPara.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, paraList))
    body.addView(spPara)

    local btnOpenPara = createStyledButton("Open Selected Para", c.card, c.text)
    btnOpenPara.setOnClickListener(View.OnClickListener{
      onClick = function()
        fetchJuzAndOpen(spPara.getSelectedItemPosition() + 1, 1)
      end
    })
    body.addView(btnOpenPara)

    local lblSearch = TextView(service)
    lblSearch.setText("\nSearch in Quran (English / Arabic):")
    lblSearch.setTextColor(c.text)
    body.addView(lblSearch)

    local etSearch = EditText(service)
    etSearch.setHint("e.g. patience, mercy, Allah")
    body.addView(etSearch)

    local btnSearch = createStyledButton("Search Quran", c.accent, c.btnText)
    btnSearch.setOnClickListener(View.OnClickListener{
      onClick = function()
        local kw = etSearch.getText().toString():match("^%s*(.-)%s*$")
        if kw == "" then
          showToast("Please enter a keyword")
          return
        end
        showToast("Searching Quran...")
        local encoded = URLEncoder.encode(kw, "UTF-8")
        httpGet("https://api.alquran.cloud/v1/search/" .. encoded .. "/all/en", function(res, err)
          if not res then
            showToast("Search error: " .. tostring(err))
            return
          end
          local ok, obj = pcall(function() return JSONObject(res) end)
          if not ok or not obj or not obj.has("data") then
            showToast("No results found")
            return
          end
          local matches = obj.getJSONObject("data").getJSONArray("matches")
          if matches.length() == 0 then
            showToast("No matching verses found")
            return
          end
          showOverlayDialog("Quran Search: " .. kw, function(sBody, sc)
            local limit = math.min(matches.length(), 25)
            for i = 0, limit - 1 do
              local m = matches.getJSONObject(i)
              local sObj = m.getJSONObject("surah")
              local sNum = sObj.getInt("number")
              local aNum = m.getInt("numberInSurah")
              local card = createCardContainer(sc)
              local tv = TextView(service)
              tv.setText((SURAH_NAMES[sNum] or sObj.getString("englishName")) .. " - Ayah " .. aNum .. "\n\n" .. m.getString("text"))
              tv.setTextColor(sc.text)
              tv.setTextSize(16)
              card.addView(tv)

              local btnGo = createStyledButton("Open Surah at Ayah " .. aNum, sc.accent, sc.btnText)
              btnGo.setOnClickListener(View.OnClickListener{
                onClick = function() fetchSurahAndOpen(sNum, aNum) end
              })
              card.addView(btnGo)
              sBody.addView(card)
            end
          end)
        end)
      end
    })
    body.addView(btnSearch)
  end)
end

-- Hadith Books Section (with Smart Resume & No Auto-TTS Clash)
local function openHadithSection()
  local books = {
    {name = "Sahih al-Bukhari", slug = "urd-bukhari", count = 7563},
    {name = "Sahih Muslim", slug = "urd-muslim", count = 7563},
    {name = "Jami at-Tirmidhi", slug = "urd-tirmidhi", count = 3956},
    {name = "Sunan Abi Dawud", slug = "urd-abudawud", count = 5274},
    {name = "Sunan an-Nasa'i", slug = "urd-nasai", count = 5758},
    {name = "Sunan Ibn Majah", slug = "urd-ibnmajah", count = 4341}
  }

  local function loadHadithViewer(bookIdx, hNum)
    local b = books[bookIdx]
    if not b then return end
    showOverlayDialog(b.name .. " - Hadith #" .. tostring(hNum), function(hBody, hc)
      local tvText = TextView(service)
      tvText.setText("Loading Hadith...")
      tvText.setTextSize(savedFontSize)
      tvText.setTextColor(hc.text)
      hBody.addView(tvText)

      local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", hc.accent, hc.btnText)
      btnRetry.setVisibility(View.GONE)
      hBody.addView(btnRetry)

      local currentH = hNum
      local currentBodyText = ""

      local function fetchSingle(num)
        btnRetry.setVisibility(View.GONE)
        tvText.setText("Loading Hadith #" .. tostring(num) .. "...")
        local url = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. b.slug .. "/" .. tostring(num) .. ".json"
        httpGet(url, function(res, err)
          if not res then
            tvText.setText("Unable to load Hadith #" .. tostring(num) .. ". Check internet connection.")
            btnRetry.setVisibility(View.VISIBLE)
            return
          end
          local ok, json = pcall(function() return JSONObject(res) end)
          if ok and json and json.has("hadiths") then
            local arr = json.getJSONArray("hadiths")
            if arr.length() > 0 then
              local hObj = arr.getJSONObject(0)
              currentBodyText = hObj.optString("text", "")
              tvText.setText(b.name .. " | Hadith #" .. tostring(num) .. "\n\n" .. currentBodyText)
              -- Save Hadith Resume State
              editor.putInt("hadith_resume_book", bookIdx)
                .putInt("hadith_resume_num", num)
                .putString("hadith_resume_label", b.name .. " - Hadith #" .. tostring(num))
                .apply()
              return
            end
          end
          tvText.setText("Hadith not found.")
        end)
      end

      btnRetry.setOnClickListener(View.OnClickListener{
        onClick = function() fetchSingle(currentH) end
      })

      local btnListen = createStyledButton("Listen Urdu TTS", hc.accent, hc.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentBodyText ~= "" then
            speakUrduTTS(currentBodyText, nil)
          end
        end
      })
      hBody.addView(btnListen)

      local btnStopTts = createStyledButton("Stop Voice", hc.card, hc.text)
      btnStopTts.setOnClickListener(View.OnClickListener{
        onClick = function() stopAllAudio() end
      })
      hBody.addView(btnStopTts)

      local btnP = createStyledButton("Previous Hadith", hc.card, hc.text)
      local btnN = createStyledButton("Next Hadith", hc.accent, hc.btnText)
      hBody.addView(btnP)
      hBody.addView(btnN)

      btnP.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentH > 1 then
            stopAllAudio()
            currentH = currentH - 1
            fetchSingle(currentH)
          end
        end
      })

      btnN.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentH < b.count then
            stopAllAudio()
            currentH = currentH + 1
            fetchSingle(currentH)
          end
        end
      })

      local btnBm = createStyledButton("Bookmark Hadith", hc.card, hc.text)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentBodyText ~= "" then
            saveBookmark(b.name .. " #" .. tostring(currentH), currentBodyText, "Hadith")
          end
        end
      })
      hBody.addView(btnBm)

      fetchSingle(currentH)
    end)
  end

  showOverlayDialog("Hadith Books (Sihah-e-Sittah)", function(body, c)
    local hResumeLabel = prefs.getString("hadith_resume_label", "")
    local hResumeBook = prefs.getInt("hadith_resume_book", 0)
    local hResumeNum = prefs.getInt("hadith_resume_num", 1)

    if hResumeLabel ~= "" and hResumeBook > 0 then
      local btnResumeH = createStyledButton("Resume: " .. hResumeLabel, c.accent, c.btnText)
      btnResumeH.setOnClickListener(View.OnClickListener{
        onClick = function()
          loadHadithViewer(hResumeBook, hResumeNum)
        end
      })
      body.addView(btnResumeH)
    end

    local bookNames = {}
    for _, b in ipairs(books) do table.insert(bookNames, b.name) end

    local lblB = TextView(service)
    lblB.setText("\nSelect Hadith Book:")
    lblB.setTextColor(c.text)
    body.addView(lblB)

    local spBook = Spinner(service)
    spBook.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, bookNames))
    body.addView(spBook)

    local etNum = EditText(service)
    etNum.setHint("Enter Hadith Number (e.g. 1)")
    etNum.setInputType(2)
    body.addView(etNum)

    local btnRead = createStyledButton("Read Hadith", c.accent, c.btnText)
    btnRead.setOnClickListener(View.OnClickListener{
      onClick = function()
        local num = tonumber(etNum.getText().toString()) or 1
        if num < 1 then num = 1 end
        loadHadithViewer(spBook.getSelectedItemPosition() + 1, math.floor(num))
      end
    })
    body.addView(btnRead)
  end)
end

-- Offline 6 Kalimas & Namaz Guide (with Resume)
local function openKalimasAndNamaz()
  local kalimas = {
    {
      title = "1st Kalima (Tayyab)",
      ar = "لَا إِلٰهَ إِلَّا اللهُ مُحَمَّدٌ رَّسُولُ اللهِ",
      ur = "اللہ کے سوا کوئی معبود نہیں، حضرت محمد صلی اللہ علیہ وسلم اللہ کے رسول ہیں۔"
    },
    {
      title = "2nd Kalima (Shahadat)",
      ar = "أَشْهَدُ أَنْ لَّا إِلٰهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ وَأَنَّ مُحَمَّدًا عَبْدُهُ وَرَسُولُهُ",
      ur = "میں گواہی دیتا ہوں کہ اللہ کے سوا کوئی معبود نہیں، وہ اکیلا ہے اس کا کوئی شریک نہیں، اور میں گواہی دیتا ہوں کہ حضرت محمد صلی اللہ علیہ وسلم اللہ کے بندے اور رسول ہیں۔"
    },
    {
      title = "3rd Kalima (Tamjeed)",
      ar = "سُبْحَانَ اللهِ وَالْحَمْدُ لِلّٰهِ وَلَا إِلٰهَ إِلَّا اللهُ وَاللهُ أَكْبَرُ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ الْعَلِيِّ الْعَلِيِّ الْعَظِيمِ",
      ur = "اللہ پاک ہے اور تمام تعریفیں اللہ کے لیے ہیں، اور اللہ کے سوا کوئی معبود نہیں، اور اللہ سب سے بڑا ہے، اور گناہوں سے بچنے کی طاقت اور نیکی کرنے کی قوت صرف اللہ ہی کی طرف سے ہے جو بہت بلند اور عظمت والا ہے۔"
    },
    {
      title = "4th Kalima (Tauheed)",
      ar = "لَا إِلٰهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ يُحْيِي وَيُمِيتُ وَهُوَ حَيٌّ لَّا يَمُوتُ أَبَدًا أَبَدًا ذُو الْجَلَالِ وَالْإِكْرَامِ بِيَدِهِ الْخَيْرُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ",
      ur = "اللہ کے سوا کوئی معبود نہیں، وہ اکیلا ہے اس کا کوئی شریک نہیں، اسی کی بادشاہی ہے اور اسی کے لیے تمام تعریفیں ہیں، وہی زندہ کرتا ہے اور مارتا ہے، اور وہ ہمیشہ زندہ رہنے والا ہے جسے کبھی موت نہیں آئے گی، بڑی شان اور بزرگی والا ہے، اسی کے ہاتھ میں بھلائی ہے اور وہ ہر چیز پر قادر ہے۔"
    },
    {
      title = "5th Kalima (Astaghfar)",
      ar = "أَسْتَغْفِرُ اللهَ رَبِّي مِنْ كُلِّ ذَنْبٍ أَذْنَبْتُهُ عَمَدًا أَوْ خَطَأً سِرًّا أَوْ عَلَانِيَةً وَأَتُوبُ إِلَيْهِ مِنَ الذَّنْبِ الَّذِي أَعْلَمُ وَمِنَ الذَّنْبِ الَّذِي لَا أَعْلَمُ إِنَّكَ أَنْتَ عَلَّامُ الْغُيُوبِ وَسَتَّارُ الْعُيُوبِ وَغَفَّارُ الذُّنُوبِ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ الْعَلِيِّ الْعَظِيمِ",
      ur = "میں اپنے پروردگار اللہ سے ہر اس گناہ کی معافی مانگتا ہوں جو میں نے جان بوجھ کر یا بھول چوک سے، چھپ کر یا کھلم کھلا کیا، اور میں اس کے حضور توبہ کرتا ہوں اس گناہ سے بھی جسے میں جانتا ہوں اور اس گناہ سے بھی جسے میں نہیں جانتا۔ بے شک تو غیبوں کا جاننے والا، عیبوں کا چھپانے والا اور گناہوں کا بخشنے والا ہے۔"
    },
    {
      title = "6th Kalima (Radd-e-Kufr)",
      ar = "اللّٰهُمَّ إِنِّي أَعُوذُ بِكَ مِنْ أَنْ أُشْرِكَ بِكَ شَيْئًا وَأَنَا أَعْلَمُ بِهِ وَأَسْتَغْفِرُكَ لِمَا لَا أَعْلَمُ بِهِ تُبْتُ عَنْهُ وَتَبَرَّأْتُ مِنَ الْكُفْرِ وَالشِّرْكِ وَالْكِذْبِ وَالْغِيبَةِ وَالْبِدْعَةِ وَالنَّمِيمَةِ وَالْفَوَاحِشِ وَالْبُهْتَانِ وَالْمَعَاصِي كُلِّهَا وَأَسْلَمْتُ وَأَقُولُ لَا إِلٰهَ إِلَّا اللهُ مُحَمَّدٌ رَّسُولُ اللهِ",
      ur = "اے اللہ میں تیری پناہ مانگتا ہوں اس بات سے کہ میں جان بوجھ کر کسی چیز کو تیرا شریک ٹھہراؤں، اور تجھ سے بخشش مانگتا ہوں اس شرک سے جسے میں نہیں جانتا، میں نے اس سے توبہ کی اور بیزار ہوا کفر، شرک، جھوٹ، غیبت، بدعت، چغلی، بے حیائی، بہتان اور تمام گناہوں سے، اور میں اسلام لایا اور کہتا ہوں کہ اللہ کے سوا کوئی معبود نہیں، حضرت محمد صلی اللہ علیہ وسلم اللہ کے رسول ہیں۔"
    },
    {
      title = "Wuzu & Essential Namaz Guide",
      ar = "فرائضِ وضو (4): 1۔ پورا چہرہ دھونا 2۔ کہنیوں سمیت دونوں ہاتھ دھونا 3۔ چوتھائی سر کا مسح کرنا 4۔ ٹخنوں سمیت دونوں پاؤں دھونا۔",
      ur = "نماز کے بنیادی ارکان: تکبیرِ تحریمہ (اللہ اکبر)، قیام (ثناء، سورۃ الفاتحہ اور کوئی سورت)، رکوع (سبحان ربی العظیم)، قومہ (سمع اللہ لمن حمدہ، ربنا لک الحمد)، دو سجدے (سبحان ربی الاعلیٰ)، اور قعدہ اخیرہ (التحیات، درودِ ابراہیمی، دعائے ماثورہ اور دونوں طرف سلام پھیرنا)۔"
    }
  }

  local function openSingleKalima(idx)
    local k = kalimas[idx]
    if not k then return end
    editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply()
    showOverlayDialog(k.title, function(body, c)
      local card = createCardContainer(c)
      local tvB = TextView(service)
      tvB.setText(k.ar .. "\n\n" .. k.ur)
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize + 1)
      card.addView(tvB)
      body.addView(card)

      local btnCopy = createStyledButton("Copy", c.accent, c.btnText)
      btnCopy.setOnClickListener(View.OnClickListener{
        onClick = function() copyToClipboard(k.title .. "\n" .. k.ar .. "\n" .. k.ur) end
      })
      body.addView(btnCopy)
    end)
  end

  showOverlayDialog("6 Kalimas & Namaz Guide", function(body, c)
    local kResIdx = prefs.getInt("kalima_resume_idx", 0)
    local kResLabel = prefs.getString("kalima_resume_label", "")
    if kResIdx > 0 and kResLabel ~= "" then
      local btnRes = createStyledButton("Resume: " .. kResLabel, c.accent, c.btnText)
      btnRes.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleKalima(kResIdx) end
      })
      body.addView(btnRes)
    end

    for idx, k in ipairs(kalimas) do
      local card = createCardContainer(c)
      local tvT = TextView(service)
      tvT.setText(k.title)
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvB = TextView(service)
      tvB.setText("\n" .. k.ar .. "\n\n" .. k.ur)
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize)
      card.addView(tvB)

      local btnOpenFocus = createStyledButton("Open & Mark Last Read", c.bg, c.text)
      btnOpenFocus.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleKalima(idx) end
      })
      card.addView(btnOpenFocus)

      local btnCopy = createStyledButton("Copy", c.bg, c.text)
      btnCopy.setOnClickListener(View.OnClickListener{
        onClick = function()
          editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply()
          copyToClipboard(k.title .. "\n" .. k.ar .. "\n" .. k.ur)
        end
      })
      card.addView(btnCopy)
      body.addView(card)
    end
  end)
end

-- Masnoon Duain (with Resume)
local function openMasnoonDuain()
  local duas = {
    {title = "Subah Uthne Ki Dua", ar = "اَلْحَمْدُ لِلّٰهِ الَّذِيْ أَحْيَانَا بَعْدَ مَا أَمَاتَنَا وَإِلَيْهِ النُّشُوْرُ", ur = "تمام تعریفیں اللہ کے لیے ہیں جس نے ہمیں موت (نیند) کے بعد زندہ کیا اور اسی کی طرف لوٹ کر جانا ہے۔"},
    {title = "Sone Se Pehle Ki Dua", ar = "اَللّٰهُمَّ بِاسْمِكَ أَمُوْتُ وَأَحْيَا", ur = "اے اللہ! میں تیرے ہی نام کے ساتھ مرتا ہوں (سوتا ہوں) اور زندہ ہوتا ہوں (جاگتا ہوں)۔"},
    {title = "Khana Khane Se Pehle Ki Dua", ar = "بِسْمِ اللهِ وَعَلَى بَرَكَةِ اللهِ", ur = "اللہ کے نام سے اور اللہ کی برکت پر (کھانا شروع کرتا ہوں)۔"},
    {title = "Khana Khane Ke Baad Ki Dua", ar = "اَلْحَمْدُ لِلّٰهِ الَّذِيْ أَطْعَمَنَا وَسَقَانَا وَجَعَلَنَا مُسْلِمِيْنَ", ur = "تمام تعریفیں اللہ کے لیے ہیں جس نے ہمیں کھلایا اور پلایا اور ہمیں مسلمان بنایا۔"},
    {title = "Ghar Se Nikalne Ki Dua", ar = "بِسْمِ اللهِ تَوَكَّلْتُ عَلَى اللهِ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ", ur = "اللہ کے نام سے، میں نے اللہ پر بھروسہ کیا، اور گناہوں سے بچنے اور نیکی کرنے کی طاقت صرف اللہ ہی کی مدد سے ہے۔"},
    {title = "Masjid Mein Dakhil Hone Ki Dua", ar = "اَللّٰهُمَّ افْتَحْ لِيْ أَبْوَابَ رَحْمَتِكَ", ur = "اے اللہ! میرے لیے اپنی رحمت کے دروازے کھول دے۔"},
    {title = "Masjid Se Nikalne Ki Dua", ar = "اَللّٰهُمَّ إِنِّيْ أَسْأَلُكَ مِنْ فَضْلِكَ", ur = "اے اللہ! بے شک میں تجھ سے تیرا فضل مانگتا ہوں۔"},
    {title = "Safar Ki Dua", ar = "سُبْحَانَ الَّذِيْ سَخَّرَ لَنَا هٰذَا وَمَا كُنَّا لَهُ مُقْرِنِيْنَ وَإِنَّا إِلَى رَبِّنَا لَمُنْقَلِبُوْنَ", ur = "پاک ہے وہ ذات جس نے اس سواری کو ہمارے بس میں کر دیا حالانکہ ہم اسے قابو کرنے والے نہ تھے، اور بے شک ہم اپنے رب کی طرف لوٹنے والے ہیں۔"},
    {title = "Ilm Mein Izafe Ki Dua", ar = "رَبِّ زِدْنِيْ عِلْمًا", ur = "اے میرے رب! میرے علم میں اضافہ فرما۔"},
    {title = "Waldain Ke Liye Dua", ar = "رَبِّ ارْحَمْهُمَا كَمَا رَبَّيَانِيْ صَغِيْرًا", ur = "اے میرے رب! ان دونوں (ماں باپ) پر رحم فرما جیسا کہ انہوں نے بچپن میں میری پرورش کی۔"}
  }

  local function openSingleDua(idx)
    local d = duas[idx]
    if not d then return end
    editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply()
    showOverlayDialog(d.title, function(body, c)
      local card = createCardContainer(c)
      local tvB = TextView(service)
      tvB.setText(d.ar .. "\n\n" .. d.ur)
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize + 1)
      card.addView(tvB)
      body.addView(card)

      local btnBm = createStyledButton("Bookmark Dua", c.accent, c.btnText)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function() saveBookmark(d.title, d.ar .. "\n\n" .. d.ur, "Dua") end
      })
      body.addView(btnBm)
    end)
  end

  showOverlayDialog("Masnoon Duain", function(body, c)
    local dResIdx = prefs.getInt("dua_resume_idx", 0)
    local dResLabel = prefs.getString("dua_resume_label", "")
    if dResIdx > 0 and dResLabel ~= "" then
      local btnRes = createStyledButton("Resume: " .. dResLabel, c.accent, c.btnText)
      btnRes.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleDua(dResIdx) end
      })
      body.addView(btnRes)
    end

    for idx, d in ipairs(duas) do
      local card = createCardContainer(c)
      local tvT = TextView(service)
      tvT.setText(d.title)
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvB = TextView(service)
      tvB.setText("\n" .. d.ar .. "\n\n" .. d.ur)
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize)
      card.addView(tvB)

      local btnOpenDua = createStyledButton("Open & Mark Last Read", c.bg, c.text)
      btnOpenDua.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleDua(idx) end
      })
      card.addView(btnOpenDua)

      local btnBm = createStyledButton("Bookmark Dua", c.bg, c.text)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function()
          editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply()
          saveBookmark(d.title, d.ar .. "\n\n" .. d.ur, "Dua")
        end
      })
      card.addView(btnBm)
      body.addView(card)
    end
  end)
end

-- Complete 99 Asma-ul-Husna
local function openAsmaUlHusna()
  local names = {
    "1. الرَّحْمٰنُ - نہایت مہربان", "2. الرَّحِيْمُ - بے حد رحم والا", "3. الْمَلِكُ - حقیقی بادشاہ",
    "4. الْقُدُّوْسُ - ہر عیب سے پاک", "5. السَّلَامُ - سلامتی دینے والا", "6. الْمُؤْمِنُ - امن دینے والا",
    "7. الْمُهَيْمِنُ - نگہبان", "8. الْعَزِيْزُ - سب پر غالب", "9. الْجَبَّارُ - زبردست",
    "10. الْمُتَكَبِّرُ - بڑائی والا", "11. الْخَالِقُ - پیدا کرنے والا", "12. الْبَارِئُ - جان ڈالنے والا",
    "13. الْمُصَوِّرُ - صورت بنانے والا", "14. الْغَفَّارُ - بہت بخشنے والا", "15. الْقَهَّارُ - سب کو قابو میں رکھنے والا",
    "16. الْوَهَّابُ - سب کچھ عطا کرنے والا", "17. الرَّزَّاقُ - روزی دینے والا", "18. الْفَتَّاحُ - کھولنے والا",
    "19. الْعَلِيْمُ - سب کچھ جاننے والا", "20. الْقَابِضُ - روزی تنگ کرنے والا", "21. الْبَاسِطُ - روزی کشادہ کرنے والا",
    "22. الْخَافِضُ - پست کرنے والا", "23. الرَّافِعُ - بلند کرنے والا", "24. الْمُعِزُّ - عزت دینے والا",
    "25. الْمُذِلُّ - ذلت دینے والا", "26. السَّمِيْعُ - سب کچھ سننے والا", "27. الْبَصِيْرُ - سب کچھ دیکھنے والا",
    "28. الْحَكَمُ - فیصلہ کرنے والا", "29. الْعَدْلُ - انصاف کرنے والا", "30. اللَّطِيْفُ - باریک بین و مہربان",
    "31. الْخَبِيْرُ - ہر بات سے باخبر", "32. الْحَلِيْمُ - بردبار", "33. الْعَظِيْمُ - بہت عظمت والا",
    "34. الْغَفُوْرُ - بہت بخشنے والا", "35. الشَّكُوْرُ - قدر دان", "36. الْعَلِيُّ - سب سے بلند",
    "37. الْكَبِيْرُ - سب سے بڑا", "38. الْحَفِيْظُ - حفاظت کرنے والا", "39. الْمُقِيْتُ - روزی پہنچانے والا",
    "40. الْحَسِيْبُ - حساب لینے والا", "41. الْجَلِيْلُ - بلند مرتبے والا", "42. الْكَرِيْمُ - کرم کرنے والا",
    "43. الرَّقِيْبُ - نگہبان", "44. الْمُجِيْبُ - دعائیں قبول کرنے والا", "45. الْوَاسِعُ - وسعت والا",
    "46. الْحَكِيْمُ - حکمت والا", "47. الْوَدُوْدُ - محبت کرنے والا", "48. الْمَجِيْدُ - بڑی شان والا",
    "49. الْبَاعِثُ - اٹھانے والا", "50. الشَّهِيْدُ - حاضر و ناظر", "51. الْحَقُّ - برحق",
    "52. الْوَكِيْلُ - کارساز", "53. الْقَوِيُّ - طاقتور", "54. الْمَتِيْنُ - مضبوط",
    "55. الْوَلِيُّ - مددگار", "56. الْحَمِيْدُ - تعریف کے لائق", "57. الْمُحْصِيْ - شمار کرنے والا",
    "58. الْمُبْدِئُ - پہلی بار پیدا کرنے والا", "59. الْمُعِيْدُ - دوبارہ پیدا کرنے والا", "60. الْمُحْيِيْ - زندہ کرنے والا",
    "61. الْمُمِيْتُ - موت دینے والا", "62. الْحَيُّ - ہمیشہ زندہ", "63. الْقَيُّوْمُ - سب کو قائم رکھنے والا",
    "64. الْوَاجِدُ - پانے والا", "65. الْمَاجِدُ - بزرگی والا", "66. الْوَاحِدُ - اکیلا",
    "67. الْأَحَدُ - یکتا", "68. الصَّمَدُ - بے نیاز", "69. الْقَادِرُ - قدرت والا",
    "70. الْمُقْتَدِرُ - مکمل اختیار والا", "71. الْمُقَدِّمُ - آگے کرنے والا", "72. الْمُؤَخِّرُ - پیچھے کرنے والا",
    "73. الْأَوَّلُ - سب سے پہلے", "74. الْآخِرُ - سب کے بعد", "75. الظَّاهِرُ - ظاہر",
    "76. الْبَاطِنُ - پوشیدہ", "77. الْوَالِيْ - مالک و حاکم", "78. الْمُتَعَالِيْ - سب سے بلند و برتر",
    "79. الْبَرُّ - احسان کرنے والا", "80. التَّوَّابُ - توبہ قبول کرنے والا", "81. الْمُنْتَقِمُ - بدلہ لینے والا",
    "82. الْعَفُوُّ - معاف کرنے والا", "83. الرَّءُوْفُ - نہایت شفیق", "84. مَالِكُ الْمُلْكِ - بادشاہی کا مالک",
    "85. ذُو الْجَلَالِ وَالْإِكْرَامِ - جلال اور اکرام والا", "86. الْمُقْسِطُ - انصاف کرنے والا", "87. الْجَامِعُ - جمع کرنے والا",
    "88. الْغَنِيُّ - بے پرواہ و غنی", "89. الْمُغْنِيْ - غنی کرنے والا", "90. الْمَانِعُ - روکنے والا",
    "91. الضَّارُّ - نقصان پہنچانے کا اختیار رکھنے والا", "92. النَّافِعُ - نفع پہنچانے والا", "93. النُّوْرُ - نور",
    "94. الْهَادِيْ - ہدایت دینے والا", "95. الْبَدِيْعُ - بے مثال پیدا کرنے والا", "96. الْبَاقِيْ - ہمیشہ باقی رہنے والا",
    "97. الْوَارِثُ - سب کا وارث", "98. الرَّشِيْدُ - سیدھی راہ دکھانے والا", "99. الصَّبُوْرُ - بڑے صبر والا"
  }
  showOverlayDialog("99 Asma-ul-Husna", function(body, c)
    for _, n in ipairs(names) do
      local card = createCardContainer(c)
      local tv = TextView(service)
      tv.setText(n)
      tv.setTextColor(c.text)
      tv.setTextSize(savedFontSize)
      card.addView(tv)
      body.addView(card)
    end
  end)
end

-- Helper: Time Math & Exact Qibla Calculation
local function shiftTimeMinutes(hhmmStr, deltaMinutes)
  local clean = tostring(hhmmStr):match("(%d+:%d+)")
  if not clean then return tostring(hhmmStr) end
  local h, m = clean:match("(%d+):(%d+)")
  h, m = tonumber(h), tonumber(m)
  local total = (h * 60 + m + deltaMinutes) % (24 * 60)
  if total < 0 then total = total + 24 * 60 end
  local nh = math.floor(total / 60)
  local nm = total % 60
  return string.format("%02d:%02d", nh, nm)
end

local function computeQiblaDirection(latDeg, lonDeg)
  local kaabaLat = math.rad(21.422487)
  local kaabaLon = math.rad(39.826206)
  local lat = math.rad(latDeg)
  local lon = math.rad(lonDeg)
  local dLon = kaabaLon - lon
  local y = math.sin(dLon) * math.cos(kaabaLat)
  local x = math.cos(lat) * math.sin(kaabaLat) - math.sin(lat) * math.cos(kaabaLat) * math.cos(dLon)
  local brng = math.deg(math.atan2(y, x))
  brng = (brng + 360) % 360

  local dirs = {"North", "North-Northeast", "Northeast", "East-Northeast", "East", "East-Southeast", "Southeast", "South-Southeast", "South", "South-Southwest", "Southwest", "West-Southwest", "West", "West-Northwest", "Northwest", "North-Northwest"}
  local idx = math.floor(((brng + 11.25) % 360) / 22.5) + 1
  return string.format("%.1f° (%s)", brng, dirs[idx] or "West")
end

-- Live Prayer Times (Swipe-by-Swipe Cards + Ishraq + Zawal + Qibla)
local function openPrayerTimes()
  showOverlayDialog("Live Prayer Times", function(body, c)
    local etCity = EditText(service)
    etCity.setText(savedCity)
    etCity.setHint("City (e.g. Rajanpur, Faisalabad, Lahore)")
    body.addView(etCity)

    local etCountry = EditText(service)
    etCountry.setText(savedCountry)
    etCountry.setHint("Country (e.g. Pakistan)")
    body.addView(etCountry)

    local btnFetch = createStyledButton("Get Prayer Times", c.accent, c.btnText)
    body.addView(btnFetch)

    local cardsContainer = LinearLayout(service)
    cardsContainer.setOrientation(LinearLayout.VERTICAL)
    body.addView(cardsContainer)

    local function addSwipeCard(label, value)
      local card = createCardContainer(c)
      local tv = TextView(service)
      tv.setText(label .. ": " .. value)
      tv.setTextColor(c.text)
      tv.setTextSize(savedFontSize)
      card.addView(tv)
      cardsContainer.addView(card)
    end

    local function fetchTimes(city, country)
      cardsContainer.removeAllViews()
      addSwipeCard("Status", "Fetching timings for " .. city .. "...")

      local url = "https://api.aladhan.com/v1/timingsByCity?city=" .. URLEncoder.encode(city, "UTF-8") .. "&country=" .. URLEncoder.encode(country, "UTF-8") .. "&method=1&school=" .. tostring(savedAsrSchool)
      httpGet(url, function(res, err)
        cardsContainer.removeAllViews()
        if not res then
          addSwipeCard("Network Error", tostring(err))
          local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
          btnRetry.setOnClickListener(View.OnClickListener{
            onClick = function() fetchTimes(city, country) end
          })
          cardsContainer.addView(btnRetry)
          return
        end

        local ok, json = pcall(function() return JSONObject(res) end)
        if ok and json and json.has("data") then
          local data = json.getJSONObject("data")
          local t = data.getJSONObject("timings")
          local hijri = data.getJSONObject("date").getJSONObject("hijri")
          local meta = data.getJSONObject("meta")

          local lat = meta.optDouble("latitude", 29.1044)
          local lon = meta.optDouble("longitude", 70.3301)
          local qiblaStr = computeQiblaDirection(lat, lon)

          local sunriseRaw = t.getString("Sunrise")
          local dhuhrRaw = t.getString("Dhuhr")
          local ishraqTime = shiftTimeMinutes(sunriseRaw, 15)
          local zawalStart = shiftTimeMinutes(dhuhrRaw, -15)
          local zawalEnd = shiftTimeMinutes(dhuhrRaw, 0)
          local asrLabel = (savedAsrSchool == 1) and "Asr (Hanafi)" or "Asr (Shafi)"

          addSwipeCard("Location", city .. ", " .. country)
          addSwipeCard("Hijri Date", hijri.getString("day") .. " " .. hijri.getJSONObject("month").getString("en") .. " " .. hijri.getString("year") .. " AH")
          addSwipeCard("Imsak (Sehri)", t.getString("Imsak"))
          addSwipeCard("Fajr", t.getString("Fajr"))
          addSwipeCard("Sunrise", sunriseRaw)
          addSwipeCard("Ishraq", ishraqTime)
          addSwipeCard("Zawal Time (Makrooh)", zawalStart .. " to " .. zawalEnd)
          addSwipeCard("Dhuhr", dhuhrRaw)
          addSwipeCard(asrLabel, t.getString("Asr"))
          addSwipeCard("Sunset", t.getString("Sunset"))
          addSwipeCard("Maghrib (Iftar)", t.getString("Maghrib"))
          addSwipeCard("Isha", t.getString("Isha"))
          addSwipeCard("Qibla Direction", qiblaStr)
        else
          addSwipeCard("Notice", "City not found. Please check spelling.")
        end
      end)
    end

    btnFetch.setOnClickListener(View.OnClickListener{
      onClick = function()
        savedCity = etCity.getText().toString():match("^%s*(.-)%s*$")
        savedCountry = etCountry.getText().toString():match("^%s*(.-)%s*$")
        if savedCity == "" then savedCity = "Rajanpur" end
        if savedCountry == "" then savedCountry = "Pakistan" end
        editor.putString("city", savedCity).putString("country", savedCountry).apply()
        fetchTimes(savedCity, savedCountry)
      end
    })

    fetchTimes(savedCity, savedCountry)
  end)
end

-- Zakat Calculator (2.5%)
local function openZakatCalculator()
  showOverlayDialog("Zakat Calculator (2.5%)", function(body, c)
    local infoTv = TextView(service)
    infoTv.setText("Enter your total eligible savings, gold/silver value, and business assets (after deducting immediate debts):")
    infoTv.setTextColor(c.subtext)
    infoTv.setTextSize(15)
    body.addView(infoTv)

    local etCash = EditText(service)
    etCash.setHint("Cash & Bank Balance")
    etCash.setInputType(8194)
    body.addView(etCash)

    local etGold = EditText(service)
    etGold.setHint("Gold & Silver Value")
    etGold.setInputType(8194)
    body.addView(etGold)

    local etBusiness = EditText(service)
    etBusiness.setHint("Business Goods / Investments")
    etBusiness.setInputType(8194)
    body.addView(etBusiness)

    local etDebt = EditText(service)
    etDebt.setHint("Debts / Liabilities to Deduct")
    etDebt.setInputType(8194)
    body.addView(etDebt)

    local btnCalc = createStyledButton("Calculate Zakat", c.accent, c.btnText)
    body.addView(btnCalc)

    local resCard = createCardContainer(c)
    local tvResult = TextView(service)
    tvResult.setText("Total Net Wealth: 0\nPayable Zakat (2.5%): 0")
    tvResult.setTextColor(c.text)
    tvResult.setTextSize(savedFontSize)
    resCard.addView(tvResult)
    body.addView(resCard)

    btnCalc.setOnClickListener(View.OnClickListener{
      onClick = function()
        local cash = tonumber(etCash.getText().toString()) or 0
        local gold = tonumber(etGold.getText().toString()) or 0
        local biz = tonumber(etBusiness.getText().toString()) or 0
        local debt = tonumber(etDebt.getText().toString()) or 0

        local netWealth = math.max(0, (cash + gold + biz) - debt)
        local zakatDue = netWealth * 0.025
        tvResult.setText(string.format("Total Net Wealth: %.2f\nPayable Zakat (2.5%%): %.2f", netWealth, zakatDue))
      end
    })
  end)
end

-- Digital Tasbeeh Counter (Clean, No Volume Button)
local function openDigitalTasbeeh()
  local function getZikrList()
    local raw = prefs.getString("tasbeeh_list_json", "")
    local ok, arr = pcall(function() return JSONArray(raw) end)
    if ok and arr and arr.length() > 0 then
      local list = {}
      for i = 0, arr.length() - 1 do
        table.insert(list, arr.getString(i))
      end
      return list
    end
    return {"SubhanAllah", "Alhamdulillah", "Allahu Akbar", "Astaghfirullah", "Durood Sharif"}
  end

  local function saveZikrList(list)
    local arr = JSONArray()
    for _, item in ipairs(list) do
      arr.put(tostring(item))
    end
    editor.putString("tasbeeh_list_json", arr.toString()).apply()
  end

  local function getTodayKey()
    local sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
    return "tasbeeh_today_" .. sdf.format(Date())
  end

  local zikrList = getZikrList()
  local activeZikr = prefs.getString("tasbeeh_active_zikr", zikrList[1])
  local soundEnabled = prefs.getBoolean("tasbeeh_sound", true)

  showOverlayDialog("Digital Tasbeeh Counter", function(body, c)
    local function getCountFor(name)
      return prefs.getInt("zikr_cnt_" .. name, 0)
    end
    local function setCountFor(name, val)
      editor.putInt("zikr_cnt_" .. name, val).apply()
    end
    local function getTargetFor(name)
      return prefs.getInt("zikr_tgt_" .. name, 33)
    end
    local function setTargetFor(name, val)
      editor.putInt("zikr_tgt_" .. name, val).apply()
    end

    -- Stats Card
    local statsCard = createCardContainer(c)
    local tvStats = TextView(service)
    tvStats.setTextColor(c.subtext)
    tvStats.setTextSize(14)
    statsCard.addView(tvStats)

    local tvDisplay = TextView(service)
    tvDisplay.setTextSize(23)
    tvDisplay.setTypeface(nil, Typeface.BOLD)
    tvDisplay.setTextColor(c.accent)
    tvDisplay.setGravity(Gravity.CENTER)
    tvDisplay.setPadding(0, 20, 0, 20)
    statsCard.addView(tvDisplay)
    body.addView(statsCard)

    local function refreshUI()
      local cnt = getCountFor(activeZikr)
      local tgt = getTargetFor(activeZikr)
      local todayTotal = prefs.getInt(getTodayKey(), 0)
      local lifetimeTotal = prefs.getInt("tasbeeh_lifetime_total", 0)
      tvStats.setText("Today's Total: " .. tostring(todayTotal) .. "  |  Lifetime Total: " .. tostring(lifetimeTotal))
      local tgtLabel = (tgt <= 0) and "Unlimited" or tostring(tgt)
      tvDisplay.setText(activeZikr .. "\nCount: " .. tostring(cnt) .. " / " .. tgtLabel)
    end

    local function incrementCount()
      local cnt = getCountFor(activeZikr) + 1
      local tgt = getTargetFor(activeZikr)
      setCountFor(activeZikr, cnt)

      local tKey = getTodayKey()
      local todayTotal = prefs.getInt(tKey, 0) + 1
      local lifetimeTotal = prefs.getInt("tasbeeh_lifetime_total", 0) + 1
      editor.putInt(tKey, todayTotal).putInt("tasbeeh_lifetime_total", lifetimeTotal).apply()

      refreshUI()

      local reached = (tgt > 0 and cnt == tgt)
      pcall(function()
        local vib = service.getSystemService(Context.VIBRATOR_SERVICE)
        if vib then
          if reached then
            vib.vibrate(280)
          else
            vib.vibrate(25)
          end
        end
      end)
      if soundEnabled then
        if reached then
          playTargetDoneSound()
          showToast("Target Reached: " .. tostring(cnt))
        else
          playTapClickSound()
        end
      elseif reached then
        showToast("Target Reached: " .. tostring(cnt))
      end
    end

    -- Main Tap Button
    local btnCount = createStyledButton("Tap to Count (+1)", c.accent, c.btnText)
    btnCount.setPadding(30, 56, 30, 56)
    btnCount.setOnClickListener(View.OnClickListener{
      onClick = function() incrementCount() end
    })
    body.addView(btnCount)

    -- Undo (-1) Button
    local btnUndo = createStyledButton("Undo / Minus (-1)", c.card, c.text)
    btnUndo.setOnClickListener(View.OnClickListener{
      onClick = function()
        local cnt = getCountFor(activeZikr)
        if cnt > 0 then
          setCountFor(activeZikr, cnt - 1)
          local tKey = getTodayKey()
          local todayTotal = math.max(0, prefs.getInt(tKey, 0) - 1)
          local lifetimeTotal = math.max(0, prefs.getInt("tasbeeh_lifetime_total", 0) - 1)
          editor.putInt(tKey, todayTotal).putInt("tasbeeh_lifetime_total", lifetimeTotal).apply()
          refreshUI()
          showToast("Count decreased by 1")
        else
          showToast("Count is already 0")
        end
      end
    })
    body.addView(btnUndo)

    -- Select Zikr Spinner
    local lblZikr = TextView(service)
    lblZikr.setText("\nSelect Zikr / Wazifa:")
    lblZikr.setTextColor(c.text)
    body.addView(lblZikr)

    local spZikr = Spinner(service)
    local function reloadSpinner()
      zikrList = getZikrList()
      spZikr.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, zikrList))
      for i, name in ipairs(zikrList) do
        if name == activeZikr then
          spZikr.setSelection(i - 1)
          break
        end
      end
    end
    reloadSpinner()

    spZikr.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
      onItemSelected = function(parent, view, pos)
        activeZikr = zikrList[pos + 1]
        editor.putString("tasbeeh_active_zikr", activeZikr).apply()
        refreshUI()
      end,
      onNothingSelected = function() end
    })
    body.addView(spZikr)

    -- Add Custom Zikr Button
    local btnAddZikr = createStyledButton("Add Custom Zikr", c.card, c.text)
    btnAddZikr.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(service)
        input.setHint("Enter Zikr (e.g. Ya Hayyu Ya Qayyum)")
        local aDlg = newJieshuoDialog("Add Custom Zikr")
        aDlg.setView(input)
        aDlg.setPositiveButton("Save", DialogInterface.OnClickListener{
          onClick = function()
            local newName = input.getText().toString():match("^%s*(.-)%s*$")
            if newName ~= "" then
              table.insert(zikrList, newName)
              saveZikrList(zikrList)
              activeZikr = newName
              editor.putString("tasbeeh_active_zikr", activeZikr).apply()
              reloadSpinner()
              refreshUI()
              showToast("Added: " .. newName)
            else
              showToast("Please enter a valid zikr")
            end
          end
        })
        aDlg.setNegativeButton("Cancel", nil)
        aDlg.show()
      end
    })
    body.addView(btnAddZikr)

    -- Set Custom Target Button
    local btnCustomTarget = createStyledButton("Set Target (33 / 100 / Custom)", c.card, c.text)
    btnCustomTarget.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(service)
        input.setHint("Enter target number (0 for Unlimited)")
        input.setInputType(2)
        local tDlg = newJieshuoDialog("Set Zikr Target")
        tDlg.setView(input)
        tDlg.setPositiveButton("Set", DialogInterface.OnClickListener{
          onClick = function()
            local num = tonumber(input.getText().toString())
            if num and num >= 0 then
              setTargetFor(activeZikr, math.floor(num))
              refreshUI()
              showToast("Target updated")
            else
              showToast("Invalid target number")
            end
          end
        })
        tDlg.setNegativeButton("Cancel", nil)
        tDlg.show()
      end
    })
    body.addView(btnCustomTarget)

    -- Tap Sound Toggle
    local btnSoundToggle = createStyledButton("Tap Click Sound: " .. (soundEnabled and "ON" or "OFF"), c.card, c.text)
    btnSoundToggle.setOnClickListener(View.OnClickListener{
      onClick = function()
        soundEnabled = not soundEnabled
        editor.putBoolean("tasbeeh_sound", soundEnabled).apply()
        btnSoundToggle.setText("Tap Click Sound: " .. (soundEnabled and "ON" or "OFF"))
      end
    })
    body.addView(btnSoundToggle)

    -- Reset Current Zikr Button
    local btnReset = createStyledButton("Reset Current Zikr Count", c.card, c.text)
    btnReset.setOnClickListener(View.OnClickListener{
      onClick = function()
        setCountFor(activeZikr, 0)
        refreshUI()
        showToast(activeZikr .. " count reset to 0")
      end
    })
    body.addView(btnReset)

    refreshUI()
  end)
end

-- My Bookmarks Section (with Single Item Remove)
local function openBookmarksMenu()
  showOverlayDialog("My Bookmarks", function(body, c, dlg)
    local arr = getBookmarks()
    if arr.length() == 0 then
      local tvEmpty = TextView(service)
      tvEmpty.setText("No bookmarks saved yet. Use the Bookmark button while reading Quran, Hadith, or Duas.")
      tvEmpty.setTextColor(c.subtext)
      tvEmpty.setTextSize(16)
      body.addView(tvEmpty)
      return
    end

    for i = arr.length() - 1, 0, -1 do
      local obj = arr.getJSONObject(i)
      local card = createCardContainer(c)
      local tvT = TextView(service)
      tvT.setText("[" .. obj.optString("category", "Saved") .. "] " .. obj.optString("title", ""))
      tvT.setTextColor(c.accent)
      tvT.setTextSize(16)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvC = TextView(service)
      tvC.setText("\n" .. obj.optString("content", ""))
      tvC.setTextColor(c.text)
      tvC.setTextSize(savedFontSize)
      card.addView(tvC)

      local btnCopy = createStyledButton("Copy", c.bg, c.text)
      btnCopy.setOnClickListener(View.OnClickListener{
        onClick = function() copyToClipboard(obj.optString("title", "") .. "\n" .. obj.optString("content", "")) end
      })
      card.addView(btnCopy)

      local idxToRemove = i
      local btnRemove = createStyledButton("Remove Bookmark", c.bg, c.text)
      btnRemove.setOnClickListener(View.OnClickListener{
        onClick = function()
          removeBookmarkAt(idxToRemove)
          showToast("Bookmark removed")
          dlg.dismiss()
          openBookmarksMenu()
        end
      })
      card.addView(btnRemove)

      body.addView(card)
    end

    local btnClear = createStyledButton("Clear All Bookmarks", c.card, c.text)
    btnClear.setOnClickListener(View.OnClickListener{
      onClick = function()
        editor.putString("bookmarks_json", "[]").apply()
        showToast("All bookmarks cleared")
        dlg.dismiss()
      end
    })
    body.addView(btnClear)
  end)
end

-- Settings Section
local function openSettings()
  showOverlayDialog("Settings", function(body, c)
    local lblTr = TextView(service)
    lblTr.setText("Select Urdu Translator:")
    lblTr.setTextColor(c.text)
    body.addView(lblTr)

    local trIds = {"ur.jalandhry", "ur.maududi", "ur.ahmedali", "ur.qadri", "ur.junagarhi"}
    local trNames = {"Fateh Muhammad Jalandhry", "Abul A'la Maududi", "Ahmed Ali", "Tahir ul Qadri", "Muhammad Junagarhi"}
    local spTr = Spinner(service)
    spTr.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, trNames))
    for i, id in ipairs(trIds) do
      if id == savedTranslator then spTr.setSelection(i - 1) end
    end
    body.addView(spTr)

    local lblUrVoice = TextView(service)
    lblUrVoice.setText("\nUrdu Translation Audio Voice:")
    lblUrVoice.setTextColor(c.text)
    body.addView(lblUrVoice)

    local voiceIds = {"mp3", "tts"}
    local voiceNames = {"Human Voice (Jalandhry MP3 / TTS for others)", "Selected Translator Voice (Urdu TTS)"}
    local spUrVoice = Spinner(service)
    spUrVoice.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, voiceNames))
    for i, id in ipairs(voiceIds) do
      if id == savedUrduAudioMode then spUrVoice.setSelection(i - 1) end
    end
    body.addView(spUrVoice)

    local lblTaf = TextView(service)
    lblTaf.setText("\nSelect Urdu Tafseer:")
    lblTaf.setTextColor(c.text)
    body.addView(lblTaf)

    local tafIds = {"ur-tafsir-ibn-kathir", "ur-tafsir-bayan-ul-quran", "ur-tazkirul-quran"}
    local tafNames = {
      "Tafseer Ibn-e-Kaseer (Urdu)",
      "Bayan-ul-Quran (Dr. Israr Ahmad)",
      "Tazkirul Quran (Maulana Wahiduddin Khan)"
    }
    local spTaf = Spinner(service)
    spTaf.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, tafNames))
    for i, id in ipairs(tafIds) do
      if id == savedTafseer then spTaf.setSelection(i - 1) end
    end
    body.addView(spTaf)

    local lblMode = TextView(service)
    lblMode.setText("\nQuran Playback and Tafseer Mode:")
    lblMode.setTextColor(c.text)
    body.addView(lblMode)

    local modeIds = {"ar", "ar_ur", "ar_ur_tafseer"}
    local modeNames = {
      "Arabic Tilawat Only",
      "Arabic Tilawat + Urdu Translation",
      "Arabic Tilawat + Urdu Translation + Tafseer"
    }
    local spMode = Spinner(service)
    spMode.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, modeNames))
    for i, id in ipairs(modeIds) do
      if id == savedPlaybackMode then spMode.setSelection(i - 1) end
    end
    body.addView(spMode)

    local lblAsr = TextView(service)
    lblAsr.setText("\nAsr Prayer Calculation Method:")
    lblAsr.setTextColor(c.text)
    body.addView(lblAsr)

    local asrSchools = {1, 0}
    local asrNames = {"Hanafi (Standard Pakistan / India)", "Shafi / Maliki / Hanbali"}
    local spAsr = Spinner(service)
    spAsr.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, asrNames))
    if savedAsrSchool == 0 then spAsr.setSelection(1) else spAsr.setSelection(0) end
    body.addView(spAsr)

    local lblFont = TextView(service)
    lblFont.setText("\nText Font Size:")
    lblFont.setTextColor(c.text)
    body.addView(lblFont)

    local fontSizes = {16, 19, 22, 26}
    local fontLabels = {"Small (16)", "Medium (19)", "Large (22)", "Extra Large (26)"}
    local spFont = Spinner(service)
    spFont.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, fontLabels))
    for i, sz in ipairs(fontSizes) do
      if sz == savedFontSize then spFont.setSelection(i - 1) end
    end
    body.addView(spFont)

    local lblTheme = TextView(service)
    lblTheme.setText("\nApp Theme:")
    lblTheme.setTextColor(c.text)
    body.addView(lblTheme)

    local themeIds = {"dark", "light"}
    local themeNames = {"Dark Mode", "Light Mode"}
    local spTheme = Spinner(service)
    spTheme.setAdapter(ArrayAdapter(service, android.R.layout.simple_spinner_dropdown_item, themeNames))
    if savedTheme == "light" then spTheme.setSelection(1) else spTheme.setSelection(0) end
    body.addView(spTheme)

    local btnSave = createStyledButton("Save Settings", c.accent, c.btnText)
    btnSave.setOnClickListener(View.OnClickListener{
      onClick = function()
        savedTranslator = trIds[spTr.getSelectedItemPosition() + 1]
        savedUrduAudioMode = voiceIds[spUrVoice.getSelectedItemPosition() + 1]
        savedTafseer = tafIds[spTaf.getSelectedItemPosition() + 1]
        savedPlaybackMode = modeIds[spMode.getSelectedItemPosition() + 1]
        savedAsrSchool = asrSchools[spAsr.getSelectedItemPosition() + 1]
        savedFontSize = fontSizes[spFont.getSelectedItemPosition() + 1]
        savedTheme = themeIds[spTheme.getSelectedItemPosition() + 1]

        editor.putString("translator", savedTranslator)
          .putString("urdu_audio_mode", savedUrduAudioMode)
          .putString("tafseer", savedTafseer)
          .putString("playback_mode", savedPlaybackMode)
          .putInt("asr_school", savedAsrSchool)
          .putInt("font_size", savedFontSize)
          .putString("theme", savedTheme)
          .apply()
        showToast("Settings Saved Successfully")
      end
    })
    body.addView(btnSave)

    local devCard = createCardContainer(c)
    local devTv = TextView(service)
    devTv.setText("Developer Info and Community\n\nDeveloped by Hafiz Muhammad Farhan\nVersion " .. CURRENT_VERSION .. "\nTelegram: Farhan Tech Lab")
    devTv.setTextColor(c.text)
    devTv.setTextSize(15)
    devCard.addView(devTv)

    local btnCheckUpd = createStyledButton("Check for Plugin Updates", c.accent, c.btnText)
    btnCheckUpd.setOnClickListener(View.OnClickListener{
      onClick = function() checkForUpdates(true) end
    })
    devCard.addView(btnCheckUpd)

    local btnTg = createStyledButton("Join Telegram Channel (Farhan Tech Lab)", c.bg, c.text)
    btnTg.setOnClickListener(View.OnClickListener{
      onClick = function() openUrl(TELEGRAM_URL) end
    })
    devCard.addView(btnTg)

    local btnWa = createStyledButton("WhatsApp Feedback", c.bg, c.text)
    btnWa.setOnClickListener(View.OnClickListener{
      onClick = function()
        openUrl("https://wa.me/" .. WHATSAPP_NUMBER .. "?text=" .. URLEncoder.encode("Assalam-o-Alaikum Hafiz Muhammad Farhan! Feedback regarding Islamic Hub Pro v" .. CURRENT_VERSION .. ":", "UTF-8"))
      end
    })
    devCard.addView(btnWa)

    body.addView(devCard)
  end)
end

-- Main Home Screen
local function showMainMenu()
  local c = getColors()
  local dlg = newJieshuoDialog(APP_NAME)

  local root = LinearLayout(service)
  root.setOrientation(LinearLayout.VERTICAL)
  root.setBackgroundColor(c.bg)
  root.setPadding(28, 28, 28, 28)

  local tvNotice = TextView(service)
  tvNotice.setText("Join Telegram channel Farhan Tech Lab for latest plugin updates")
  tvNotice.setTextColor(c.accent)
  tvNotice.setTextSize(14)
  tvNotice.setPadding(0, 0, 0, 14)
  tvNotice.setOnClickListener(View.OnClickListener{
    onClick = function() openUrl(TELEGRAM_URL) end
  })
  root.addView(tvNotice)

  local scroll = ScrollView(service)
  local slp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1)
  scroll.setLayoutParams(slp)

  local menuList = LinearLayout(service)
  menuList.setOrientation(LinearLayout.VERTICAL)

  local items = {
    {label = "Holy Quran", fn = openHolyQuranMenu},
    {label = "Hadith Books (Sihah-e-Sittah)", fn = openHadithSection},
    {label = "6 Kalimas & Namaz Guide", fn = openKalimasAndNamaz},
    {label = "Masnoon Duain", fn = openMasnoonDuain},
    {label = "99 Asma-ul-Husna", fn = openAsmaUlHusna},
    {label = "Live Prayer Times & Qibla", fn = openPrayerTimes},
    {label = "Zakat Calculator", fn = openZakatCalculator},
    {label = "Digital Tasbeeh Counter", fn = openDigitalTasbeeh},
    {label = "My Bookmarks", fn = openBookmarksMenu},
    {label = "Settings", fn = openSettings}
  }

  for _, item in ipairs(items) do
    local btn = createStyledButton(item.label, c.card, c.text)
    btn.setOnClickListener(View.OnClickListener{
      onClick = function()
        local ok, err = pcall(item.fn)
        if not ok then
          showToast("Error: " .. tostring(err))
        end
      end
    })
    menuList.addView(btn)
  end

  local btnExit = createStyledButton("Close Plugin", c.accent, c.btnText)
  btnExit.setOnClickListener(View.OnClickListener{
    onClick = function()
      stopAllAudio()
      dlg.dismiss()
    end
  })
  menuList.addView(btnExit)

  scroll.addView(menuList)
  root.addView(scroll)

  dlg.setView(root)
  dlg.show()

  if not updateCheckedOnBoot then
    updateCheckedOnBoot = true
    checkForUpdates(false)
  end
end

local okStart, errStart = pcall(showMainMenu)
if not okStart then
  showToast("Startup Error: " .. tostring(errStart))
end
