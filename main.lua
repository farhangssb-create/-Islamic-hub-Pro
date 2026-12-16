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
import "android.location.*"
import "java.net.*"
import "java.io.*"
import "java.util.*"
import "java.text.*"
import "org.json.*"

local ctx = activity or service

local APP_NAME = "Islamic Hub Pro"
local CURRENT_VERSION = "6.0"
local VERSION_JSON_URL = "https://raw.githubusercontent.com/farhangssb-create/-Islamic-hub-Pro/main/version.json"
local TELEGRAM_URL = "https://t.me/FarhanTechLab"
local WHATSAPP_GROUP_NAME = "Farhan Tech Lab"
local WHATSAPP_GROUP_URL = "https://chat.whatsapp.com/J0WCmWsuY4IEJX9PGFsXkv?s=cl&p=a&iam=2"
local WHATSAPP_NUMBER = "923323424042"
local FEEDBACK_EMAIL = "farhantechlab955@gmail.com"

local prefs = ctx.getSharedPreferences("IslamicHubProPrefs_v3", 0)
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
local savedAsrSchool = prefs.getInt("asr_school", 1)
local savedAutoLocation = prefs.getBoolean("auto_location", true)
local savedLat = tonumber(prefs.getString("last_lat", "")) or nil
local savedLon = tonumber(prefs.getString("last_lon", "")) or nil

-- Runtime State
local mediaPlayer = nil
local ttsEngine = nil
local ttsReady = false
local isPlayingAudio = false
local audioSessionToken = 0
local currentSpeed = 1.0
local autoPlayMode = "continuous"
local updateCheckedOnBoot = false
local ttsDoneCallback = nil
local toneGen = nil
local activeLocationManager = nil
local activeLocationListener = nil
local isRefreshingLocation = false

local function trimStr(s)
  return tostring(s or ""):match("^%s*(.-)%s*$") or ""
end

local function nextAudioSession()
  audioSessionToken = audioSessionToken + 1
  return audioSessionToken
end

local function playTone(toneType, durationMs, volume)
  pcall(function()
    Handler(Looper.getMainLooper()).post(Runnable{
      run = function()
        pcall(function()
          if toneGen == nil then
            toneGen = ToneGenerator(AudioManager.STREAM_NOTIFICATION, volume or 65)
          end
          toneGen.startTone(toneType, durationMs or 40)
        end)
      end
    })
  end)
end

local function playTapClickSound()
  playTone(ToneGenerator.TONE_PROP_BEEP, 40, 60)
end

local function playTargetDoneSound()
  playTone(ToneGenerator.TONE_PROP_ACK, 200, 85)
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
  pcall(function()
    Handler(Looper.getMainLooper()).post(Runnable{
      run = function()
        pcall(function()
          Toast.makeText(ctx, tostring(msg or ""), Toast.LENGTH_SHORT).show()
        end)
      end
    })
  end)
end

local function copyToClipboard(text, label)
  local ok = pcall(function()
    local cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE)
    if cm then
      local clip = ClipData.newPlainText(label or APP_NAME, tostring(text or ""))
      cm.setPrimaryClip(clip)
      showToast("Copied to clipboard")
      return true
    end
    return false
  end)
  if not ok then
    showToast("Could not copy to clipboard")
  end
end

local function safeDismissDialog(dlg)
  if dlg == nil then return end
  pcall(function()
    dlg.dismiss()
  end)
end

local function runAfterDismiss(dlg, delayMs, fn)
  safeDismissDialog(dlg)
  local delay = tonumber(delayMs) or 80
  pcall(function()
    Handler(Looper.getMainLooper()).postDelayed(Runnable{
      run = function()
        pcall(fn)
      end
    }, delay)
  end)
end

local function shareOnWhatsApp(text)
  local msg = tostring(text or "")
  local sent = pcall(function()
    local intent = Intent(Intent.ACTION_SEND)
    intent.setType("text/plain")
    intent.setPackage("com.whatsapp")
    intent.putExtra(Intent.EXTRA_TEXT, msg)
    if ctx == service then
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    end
    ctx.startActivity(intent)
  end)
  if not sent then
    pcall(function()
      local intent = Intent(Intent.ACTION_SEND)
      intent.setType("text/plain")
      intent.putExtra(Intent.EXTRA_TEXT, msg)
      local chooser = Intent.createChooser(intent, "Share on WhatsApp")
      if ctx == service then
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
      end
      ctx.startActivity(chooser)
    end)
  end
end

local function openUrl(urlStr)
  pcall(function()
    local intent = Intent(Intent.ACTION_VIEW, Uri.parse(tostring(urlStr)))
    if ctx == service then
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    end
    ctx.startActivity(intent)
  end)
end

local function openUrlSafeAfterDismiss(dlg, urlStr)
  runAfterDismiss(dlg, 80, function()
    openUrl(urlStr)
  end)
end

local function urlEncodeParam(val)
  local s = tostring(val or "")
  local encoded = nil
  pcall(function()
    encoded = tostring(URLEncoder.encode(s, "UTF-8"))
  end)
  if encoded and encoded ~= "" then
    return encoded:gsub("+", "%%20")
  end
  return s:gsub(" ", "%%20")
end

local function openEmailFeedback(subjectStr, bodyStr)
  local subj = urlEncodeParam(subjectStr or ("Islamic Hub Pro v" .. CURRENT_VERSION .. " Feedback"))
  local body = urlEncodeParam(bodyStr or ("Assalam-o-Alaikum Hafiz Muhammad Farhan,\n\nFeedback:\n"))
  local uriStr = "mailto:" .. FEEDBACK_EMAIL .. "?subject=" .. subj .. "&body=" .. body
  local opened = pcall(function()
    local intent = Intent(Intent.ACTION_SENDTO, Uri.parse(uriStr))
    if ctx == service then
      intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    end
    ctx.startActivity(intent)
  end)
  if not opened then
    copyToClipboard(FEEDBACK_EMAIL, "Developer Email")
    showToast("Mail app not found. Copied " .. FEEDBACK_EMAIL)
  end
end

local function openEmailAfterDismiss(dlg, subjectStr, bodyStr)
  runAfterDismiss(dlg, 80, function()
    openEmailFeedback(subjectStr, bodyStr)
  end)
end

local function newJieshuoDialog(titleStr)
  local dlg = nil
  local okLua = pcall(function()
    if LuaDialog ~= nil then
      dlg = LuaDialog(ctx)
      if titleStr and tostring(titleStr) ~= "" then
        dlg.setTitle(tostring(titleStr))
      end
    end
  end)
  if okLua and dlg ~= nil then
    return dlg
  end
  local bOk, builder = pcall(function()
    return AlertDialog.Builder(ctx)
  end)
  if bOk and builder ~= nil then
    if titleStr and tostring(titleStr) ~= "" then
      pcall(function() builder.setTitle(tostring(titleStr)) end)
    end
    return builder.create()
  end
  return LuaDialog(ctx)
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
  return trimStr(str)
end

local function httpGet(urlStr, callback)
  pcall(function()
    Thread(Runnable{
      run = function()
        local result = nil
        local errMsg = nil
        local conn = nil
        local ok, err = pcall(function()
          local url = URL(tostring(urlStr))
          conn = url.openConnection()
          conn.setConnectTimeout(15000)
          conn.setReadTimeout(20000)
          conn.setRequestProperty("User-Agent", "Mozilla/5.0 (Android) IslamicHubPro/" .. CURRENT_VERSION)
          local code = conn.getResponseCode()
          local stream = nil
          if code >= 200 and code < 300 then
            stream = conn.getInputStream()
          else
            stream = conn.getErrorStream()
            errMsg = "HTTP Error: " .. tostring(code)
          end
          if stream ~= nil then
            local reader = BufferedReader(InputStreamReader(stream, "UTF-8"))
            local lines = {}
            local line = reader.readLine()
            while line ~= nil do
              table.insert(lines, tostring(line))
              line = reader.readLine()
            end
            pcall(function() reader.close() end)
            local joined = table.concat(lines, "\n")
            if code >= 200 and code < 300 then
              result = joined
              errMsg = nil
            elseif joined ~= "" and errMsg == nil then
              errMsg = joined
            end
          end
        end)
        pcall(function()
          if conn then conn.disconnect() end
        end)
        if not ok then
          errMsg = tostring(err)
        end
        pcall(function()
          Handler(Looper.getMainLooper()).post(Runnable{
            run = function()
              if callback then callback(result, errMsg) end
            end
          })
        end)
      end
    }).start()
  end)
end

-- Distance in kilometers (Haversine) to detect city/location movement
local function haversineKm(lat1, lon1, lat2, lon2)
  if not lat1 or not lon1 or not lat2 or not lon2 then return 9999 end
  local r = 6371.0
  local dLat = math.rad(lat2 - lat1)
  local dLon = math.rad(lon2 - lon1)
  local a = math.sin(dLat / 2) ^ 2 +
            math.cos(math.rad(lat1)) * math.cos(math.rad(lat2)) *
            math.sin(dLon / 2) ^ 2
  local c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
  return r * c
end

local function stopLocationUpdates()
  pcall(function()
    if activeLocationManager and activeLocationListener then
      activeLocationManager.removeUpdates(activeLocationListener)
    end
  end)
  activeLocationListener = nil
  isRefreshingLocation = false
end

-- Reverse Geocode coordinates into City & Country with fallback
local function resolveCityFromCoords(lat, lon, onResolved)
  local geocodedCity = nil
  local geocodedCountry = nil
  pcall(function()
    if Geocoder.isPresent() then
      local gc = Geocoder(ctx, Locale.US)
      local list = gc.getFromLocation(lat, lon, 1)
      if list and list.size() > 0 then
        local addr = list.get(0)
        local cName = addr.getLocality() or addr.getSubAdminArea() or addr.getAdminArea()
        local coName = addr.getCountryName()
        if cName and tostring(cName):match("%S") then
          geocodedCity = tostring(cName)
        end
        if coName and tostring(coName):match("%S") then
          geocodedCountry = tostring(coName)
        end
      end
    end
  end)

  if geocodedCity and geocodedCity ~= "" then
    onResolved(geocodedCity, geocodedCountry or savedCountry)
    return
  end

  local url = "https://api.aladhan.com/v1/timings?latitude=" .. tostring(lat) .. "&longitude=" .. tostring(lon) .. "&method=1&school=" .. tostring(savedAsrSchool)
  httpGet(url, function(res)
    local cityOut = savedCity
    local countryOut = savedCountry
    if res then
      local ok, json = pcall(function() return JSONObject(res) end)
      if ok and json and json.has("data") then
        pcall(function()
          local meta = json.getJSONObject("data").optJSONObject("meta")
          if meta then
            local tz = meta.optString("timezone", "")
            if tz:find("/", 1, true) then
              local tail = tz:match("/([^/]+)$")
              if tail and tail ~= "" then
                cityOut = tail:gsub("_", " ")
              end
            end
          end
        end)
      end
    end
    onResolved(cityOut, countryOut)
  end)
end

-- Automatic Fresh Location Refresh (GPS / Network)
local function refreshCurrentLocation(forceRefresh, onComplete)
  if isRefreshingLocation and not forceRefresh then
    return
  end
  stopLocationUpdates()
  isRefreshingLocation = true

  local lm = nil
  pcall(function()
    lm = ctx.getSystemService(Context.LOCATION_SERVICE)
  end)
  activeLocationManager = lm

  if not lm then
    isRefreshingLocation = false
    if onComplete then onComplete(false, savedCity, savedCountry, savedLat, savedLon, "Location service unavailable") end
    return
  end

  local bestLoc = nil
  local providers = {"gps", "network", "passive"}
  for _, p in ipairs(providers) do
    pcall(function()
      if lm.isProviderEnabled(p) then
        local last = lm.getLastKnownLocation(p)
        if last ~= nil then
          if bestLoc == nil or last.getAccuracy() < bestLoc.getAccuracy() then
            bestLoc = last
          end
        end
      end
    end)
  end

  local function applyCoordinates(lat, lon, notifyChange)
    local movedKm = haversineKm(savedLat, savedLon, lat, lon)
    local cityChanged = false
    resolveCityFromCoords(lat, lon, function(newCity, newCountry)
      if newCity and newCity ~= "" and newCity ~= savedCity then
        cityChanged = true
      end
      savedLat = lat
      savedLon = lon
      if newCity and newCity ~= "" then savedCity = newCity end
      if newCountry and newCountry ~= "" then savedCountry = newCountry end

      pcall(function()
        editor.putString("last_lat", tostring(savedLat))
          .putString("last_lon", tostring(savedLon))
          .putString("city", savedCity)
          .putString("country", savedCountry)
          .apply()
      end)

      if notifyChange and (cityChanged or movedKm >= 3.0 or forceRefresh) then
        showToast("Location updated: " .. savedCity .. ", " .. savedCountry)
      end

      if onComplete then
        onComplete(true, savedCity, savedCountry, savedLat, savedLon, nil)
      end
    end)
  end

  local handledFix = false
  local function extractLocation(arg)
    if arg == nil then return nil end
    local locObj = nil
    pcall(function()
      if type(arg) == "userdata" and tostring(arg):find("ArrayList", 1, true) then
        local sz = arg.size()
        if sz and sz > 0 then
          locObj = arg.get(sz - 1)
        end
      else
        locObj = arg
      end
    end)
    if locObj ~= nil then
      local okCoords = pcall(function()
        local _ = locObj.getLatitude()
        local _ = locObj.getLongitude()
      end)
      if okCoords then return locObj end
    end
    return nil
  end

  local listener = LocationListener{
    onLocationChanged = function(arg)
      if handledFix then return end
      local loc = extractLocation(arg)
      if loc then
        handledFix = true
        local lat, lon = nil, nil
        local okRead = pcall(function()
          lat = loc.getLatitude()
          lon = loc.getLongitude()
        end)
        stopLocationUpdates()
        if okRead and lat and lon then
          pcall(function()
            Handler(Looper.getMainLooper()).post(Runnable{
              run = function()
                applyCoordinates(lat, lon, true)
              end
            })
          end)
        end
      end
    end,
    onStatusChanged = function(provider, status, extras) end,
    onProviderEnabled = function(provider) end,
    onProviderDisabled = function(provider) end
  }
  activeLocationListener = listener

  local requestedAny = false
  for _, p in ipairs({"network", "gps"}) do
    pcall(function()
      if lm.isProviderEnabled(p) then
        lm.requestLocationUpdates(p, 1000, 50, listener, Looper.getMainLooper())
        requestedAny = true
      end
    end)
  end

  if bestLoc ~= nil and not forceRefresh then
    handledFix = true
    stopLocationUpdates()
    applyCoordinates(bestLoc.getLatitude(), bestLoc.getLongitude(), false)
    return
  end

  if not requestedAny then
    stopLocationUpdates()
    if bestLoc ~= nil then
      applyCoordinates(bestLoc.getLatitude(), bestLoc.getLongitude(), false)
    else
      if onComplete then
        onComplete(false, savedCity, savedCountry, savedLat, savedLon, "GPS / Location is off. Using saved location: " .. savedCity)
      end
    end
    return
  end

  pcall(function()
    Handler(Looper.getMainLooper()).postDelayed(Runnable{
      run = function()
        if not handledFix then
          handledFix = true
          stopLocationUpdates()
          if bestLoc ~= nil then
            applyCoordinates(bestLoc.getLatitude(), bestLoc.getLongitude(), false)
          elseif onComplete then
            onComplete(false, savedCity, savedCountry, savedLat, savedLon, "Using saved location: " .. savedCity)
          end
        end
      end
    }, 6000)
  end)
end

-- Audio & Dual-Language TTS Engine (Overlap Safe)
local function stopAllAudio()
  nextAudioSession()
  isPlayingAudio = false
  ttsDoneCallback = nil
  if mediaPlayer ~= nil then
    local mp = mediaPlayer
    mediaPlayer = nil
    pcall(function()
      mp.setOnPreparedListener(nil)
      mp.setOnCompletionListener(nil)
      mp.setOnErrorListener(nil)
      if mp.isPlaying() then mp.stop() end
      mp.reset()
      mp.release()
    end)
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
    ttsEngine = TextToSpeech(ctx, TextToSpeech.OnInitListener{
      onInit = function(status)
        pcall(function()
          Handler(Looper.getMainLooper()).post(Runnable{
            run = function()
              if status == TextToSpeech.SUCCESS then
                ttsReady = true
                pcall(function()
                  ttsEngine.setOnUtteranceCompletedListener(TextToSpeech.OnUtteranceCompletedListener{
                    onUtteranceCompleted = function(uttId)
                      local expectedId = "islamic_hub_utt_" .. tostring(audioSessionToken)
                      if tostring(uttId) ~= expectedId then return end
                      pcall(function()
                        Handler(Looper.getMainLooper()).post(Runnable{
                          run = function()
                            isPlayingAudio = false
                            local cb = ttsDoneCallback
                            ttsDoneCallback = nil
                            if cb then cb() end
                          end
                        })
                      end)
                    end
                  })
                end)
                if onReady then onReady() end
              else
                ttsReady = false
                showToast("TTS engine not available on this device")
              end
            end
          })
        end)
      end
    })
  end)
end

local function speakWithLocale(text, langCode, countryCode, onComplete)
  stopAllAudio()
  local session = nextAudioSession()
  initTTS(function()
    if session ~= audioSessionToken or not ttsReady or not ttsEngine then return end
    isPlayingAudio = true
    ttsDoneCallback = onComplete
    pcall(function()
      ttsEngine.setLanguage(Locale(langCode, countryCode))
      ttsEngine.setSpeechRate(currentSpeed)
      local map = HashMap()
      map.put(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, "islamic_hub_utt_" .. tostring(session))
      ttsEngine.speak(tostring(text or ""), TextToSpeech.QUEUE_FLUSH, map)
    end)
  end)
end

local function speakUrduTTS(text, onComplete)
  speakWithLocale(text, "ur", "PK", onComplete)
end

local function speakArabicThenUrdu(arabicText, urduText, onAllDone)
  local ar = trimStr(arabicText)
  local ur = trimStr(urduText)
  if ar ~= "" and ur ~= "" then
    speakWithLocale(ar, "ar", "SA", function()
      local session = audioSessionToken
      pcall(function()
        Handler(Looper.getMainLooper()).postDelayed(Runnable{
          run = function()
            if session == audioSessionToken then
              speakWithLocale(ur, "ur", "PK", onAllDone)
            end
          end
        }, 200)
      end)
    end)
  elseif ar ~= "" then
    speakWithLocale(ar, "ar", "SA", onAllDone)
  elseif ur ~= "" then
    speakWithLocale(ur, "ur", "PK", onAllDone)
  elseif onAllDone then
    onAllDone()
  end
end

local function playAudioUrl(urlStr, onComplete, onError)
  stopAllAudio()
  local session = nextAudioSession()
  isPlayingAudio = true
  pcall(function()
    Thread(Runnable{
      run = function()
        local ok, err = pcall(function()
          local mp = MediaPlayer()
          mediaPlayer = mp
          mp.setAudioStreamType(AudioManager.STREAM_MUSIC)
          mp.setDataSource(tostring(urlStr))
          mp.setOnPreparedListener(MediaPlayer.OnPreparedListener{
            onPrepared = function(player)
              if session ~= audioSessionToken then
                pcall(function() player.release() end)
                return
              end
              pcall(function()
                if Build.VERSION.SDK_INT >= 23 then
                  local sp = player.getPlaybackParams()
                  sp.setSpeed(currentSpeed)
                  player.setPlaybackParams(sp)
                end
              end)
              pcall(function() player.start() end)
            end
          })
          mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{
            onCompletion = function(player)
              if session ~= audioSessionToken then return end
              isPlayingAudio = false
              if onComplete then
                pcall(function()
                  Handler(Looper.getMainLooper()).post(Runnable{
                    run = function()
                      if session == audioSessionToken then onComplete() end
                    end
                  })
                end)
              end
            end
          })
          mp.setOnErrorListener(MediaPlayer.OnErrorListener{
            onError = function(player, what, extra)
              if session ~= audioSessionToken then return true end
              isPlayingAudio = false
              if onError then
                pcall(function()
                  Handler(Looper.getMainLooper()).post(Runnable{
                    run = function()
                      if session == audioSessionToken then onError() end
                    end
                  })
                end)
              end
              return true
            end
          })
          mp.prepareAsync()
        end)
        if not ok then
          if session == audioSessionToken then
            isPlayingAudio = false
            if onError then
              pcall(function()
                Handler(Looper.getMainLooper()).post(Runnable{
                  run = function()
                    if session == audioSessionToken then onError() end
                  end
                })
              end)
            end
          end
        end
      end
    }).start()
  end)
end

-- Smart Jieshuo Plugin Path Detection
local function findScriptFilePath()
  local candidatePaths = {}
  local ok, info = pcall(function() return debug.getinfo(1, "S") end)
  if ok and info and info.source then
    local src = info.source
    if src:sub(1, 1) == "@" then src = src:sub(2) end
    if src:sub(1, 1) == "/" then table.insert(candidatePaths, src) end
  end

  local baseDirs = {
    "/storage/emulated/0/解说/Plugins",
    "/storage/emulated/0/Jieshuo/Plugins",
    "/storage/emulated/0/Android/data/com.nirenr.talkman/files/Plugins",
    "/sdcard/解说/Plugins",
    "/sdcard/Jieshuo/Plugins"
  }
  local fileNames = {
    "main.lua", "init.lua", "Islamic Hub Pro.lua", "Islamic_Hub_Pro.lua", "islamic_hub_pro.lua"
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
          local arrLen = 0
          pcall(function() arrLen = list.length end)
          if arrLen and arrLen > 0 then
            for i = 0, arrLen - 1 do
              pcall(function()
                local sub = list[i]
                if sub and sub.isDirectory() then
                  for _, fname in ipairs(fileNames) do
                    table.insert(candidatePaths, sub.getAbsolutePath() .. "/" .. fname)
                  end
                end
              end)
            end
          end
        end
      end
    end)
  end

  for _, path in ipairs(candidatePaths) do
    local fOk, f = pcall(function() return File(path) end)
    if fOk and f and f.exists() and f.isFile() and f.canWrite() then
      local valid = false
      pcall(function()
        local br = BufferedReader(FileReader(f))
        for _ = 1, 30 do
          local line = br.readLine()
          if line == nil then break end
          if tostring(line):find("Islamic Hub Pro", 1, true) then
            valid = true
            break
          end
        end
        br.close()
      end)
      if valid then return path end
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

-- UI Helpers
local function createStyledButton(text, bgColor, textColor)
  local btn = Button(ctx)
  btn.setText(tostring(text))
  btn.setAllCaps(false)
  btn.setTextSize(16)
  btn.setTextColor(textColor)
  pcall(function()
    local gd = GradientDrawable()
    gd.setColor(bgColor)
    gd.setCornerRadius(14)
    btn.setBackground(gd)
  end)
  local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
  lp.setMargins(0, 8, 0, 8)
  btn.setLayoutParams(lp)
  btn.setPadding(22, 20, 22, 20)
  return btn
end

local function createCardContainer(c)
  local layout = LinearLayout(ctx)
  layout.setOrientation(LinearLayout.VERTICAL)
  pcall(function()
    local gd = GradientDrawable()
    gd.setColor(c.card)
    gd.setCornerRadius(16)
    gd.setStroke(2, c.border)
    layout.setBackground(gd)
  end)
  local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT)
  lp.setMargins(0, 10, 0, 10)
  layout.setLayoutParams(lp)
  layout.setPadding(22, 22, 22, 22)
  return layout
end

local function showOverlayDialog(titleText, buildContentFn, onDismissFn)
  local c = getColors()
  local dlg = newJieshuoDialog("")
  local root = LinearLayout(ctx)
  root.setOrientation(LinearLayout.VERTICAL)
  root.setBackgroundColor(c.bg)
  root.setPadding(24, 24, 24, 24)

  local btnBack = createStyledButton("Go Back", c.accent, c.btnText)
  btnBack.setOnClickListener(View.OnClickListener{
    onClick = function()
      stopAllAudio()
      safeDismissDialog(dlg)
    end
  })
  root.addView(btnBack)

  if titleText and tostring(titleText) ~= "" then
    local tvHeading = TextView(ctx)
    tvHeading.setText(tostring(titleText))
    tvHeading.setTextSize(19)
    tvHeading.setTypeface(nil, Typeface.BOLD)
    tvHeading.setTextColor(c.accent)
    tvHeading.setPadding(4, 10, 4, 14)
    root.addView(tvHeading)
  end

  local scroll = ScrollView(ctx)
  local slp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1)
  scroll.setLayoutParams(slp)

  local body = LinearLayout(ctx)
  body.setOrientation(LinearLayout.VERTICAL)
  if buildContentFn then
    local okB, errB = pcall(function()
      buildContentFn(body, c, dlg)
    end)
    if not okB then
      local tvErr = TextView(ctx)
      tvErr.setText("Display error: " .. tostring(errB))
      tvErr.setTextColor(c.text)
      body.addView(tvErr)
    end
  end
  scroll.addView(body)
  root.addView(scroll)

  pcall(function()
    dlg.setOnDismissListener(DialogInterface.OnDismissListener{
      onDismiss = function()
        stopAllAudio()
        stopLocationUpdates()
        if onDismissFn then
          pcall(onDismissFn)
        end
      end
    })
  end)

  pcall(function()
    dlg.setView(root)
    dlg.show()
  end)
  return dlg
end

local function showRetryDialog(titleText, errorMessage, retryFn)
  showOverlayDialog(titleText, function(body, c, dlg)
    local card = createCardContainer(c)
    local tvErr = TextView(ctx)
    tvErr.setText(tostring(errorMessage or "An error occurred."))
    tvErr.setTextColor(c.text)
    tvErr.setTextSize(savedFontSize)
    card.addView(tvErr)
    body.addView(card)

    local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
    btnRetry.setOnClickListener(View.OnClickListener{
      onClick = function()
        safeDismissDialog(dlg)
        if retryFn then retryFn() end
      end
    })
    body.addView(btnRetry)
  end)
end

local function showUpdateDialog(remoteVersion, downloadUrl, releaseNotes, parentDlg)
  runAfterDismiss(parentDlg, 80, function()
    local c = getColors()
    local dlg = newJieshuoDialog("")
    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(c.bg)
    root.setPadding(30, 30, 30, 30)

    local titleTv = TextView(ctx)
    titleTv.setText("Update Available: v" .. tostring(remoteVersion))
    titleTv.setTextSize(19)
    titleTv.setTypeface(nil, Typeface.BOLD)
    titleTv.setTextColor(c.accent)
    titleTv.setPadding(0, 0, 0, 10)
    root.addView(titleTv)

    local sub = TextView(ctx)
    sub.setText("Current Version: v" .. CURRENT_VERSION .. "\n\nWhat's New:")
    sub.setTextSize(15)
    sub.setTextColor(c.subtext)
    sub.setPadding(0, 0, 0, 10)
    root.addView(sub)

    local scroll = ScrollView(ctx)
    local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 420)
    scroll.setLayoutParams(lp)
    scroll.setBackgroundColor(c.card)
    scroll.setPadding(20, 20, 20, 20)

    local notesTv = TextView(ctx)
    notesTv.setText(tostring(releaseNotes or "Bug fixes and improvements."))
    notesTv.setTextSize(15)
    notesTv.setTextColor(c.text)
    scroll.addView(notesTv)
    root.addView(scroll)

    local btnUpdate = Button(ctx)
    btnUpdate.setText("Update Now")
    btnUpdate.setAllCaps(false)
    btnUpdate.setBackgroundColor(c.accent)
    btnUpdate.setTextColor(c.btnText)

    local btnLater = Button(ctx)
    btnLater.setText("Later")
    btnLater.setAllCaps(false)
    btnLater.setBackgroundColor(c.card)
    btnLater.setTextColor(c.text)

    btnUpdate.setOnClickListener(View.OnClickListener{
      onClick = function()
        btnUpdate.setEnabled(false)
        btnUpdate.setText("Downloading...")
        httpGet(downloadUrl, function(codeData, err)
          if codeData and #tostring(codeData) > 200 then
            local targetPath = findScriptFilePath()
            if targetPath then
              local wrote = pcall(function()
                local fos = FileOutputStream(targetPath, false)
                local fw = OutputStreamWriter(fos, "UTF-8")
                fw.write(tostring(codeData))
                fw.flush()
                fw.close()
              end)
              if wrote then
                safeDismissDialog(dlg)
                local okDlg = newJieshuoDialog("Update Successful")
                okDlg.setMessage("Islamic Hub Pro has been updated to Version " .. tostring(remoteVersion) .. " at:\n" .. targetPath .. "\n\nPlease reopen the plugin to apply changes.")
                okDlg.setPositiveButton("OK", nil)
                pcall(function() okDlg.show() end)
                return
              end
            end
            copyToClipboard(codeData, "Islamic Hub Pro v" .. tostring(remoteVersion))
            safeDismissDialog(dlg)
            local clipDlg = newJieshuoDialog("Update Downloaded")
            clipDlg.setMessage("Could not locate plugin path automatically. The v" .. tostring(remoteVersion) .. " code has been copied to your clipboard.")
            clipDlg.setPositiveButton("OK", nil)
            pcall(function() clipDlg.show() end)
          else
            btnUpdate.setEnabled(true)
            btnUpdate.setText("Update Now")
            showToast("Download failed: " .. tostring(err))
          end
        end)
      end
    })

    btnLater.setOnClickListener(View.OnClickListener{
      onClick = function() safeDismissDialog(dlg) end
    })

    root.addView(btnUpdate)
    root.addView(btnLater)
    pcall(function()
      dlg.setView(root)
      dlg.show()
    end)
  end)
end

local function checkForUpdates(manual, parentDlg)
  if manual then showToast("Checking for updates...") end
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
    local remoteVer = trimStr(json.optString("version", CURRENT_VERSION))
    local dlUrl = trimStr(json.optString("url", ""))
    local notes = json.optString("notes", "")
    if remoteVer ~= "" and compareVersions(remoteVer, CURRENT_VERSION) > 0 and dlUrl ~= "" then
      pcall(function()
        showUpdateDialog(remoteVer, dlUrl, notes, parentDlg)
      end)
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
  obj.put("title", tostring(title or ""))
  obj.put("content", tostring(content or ""))
  obj.put("category", tostring(category or "General"))
  arr.put(obj)
  pcall(function()
    editor.putString("bookmarks_json", arr.toString()).apply()
  end)
  showToast("Saved to Bookmarks (" .. tostring(category or "General") .. ")")
end

local function removeBookmarkAt(indexZeroBased)
  local arr = getBookmarks()
  local newArr = JSONArray()
  for i = 0, arr.length() - 1 do
    if i ~= indexZeroBased then
      pcall(function()
        newArr.put(arr.getJSONObject(i))
      end)
    end
  end
  pcall(function()
    editor.putString("bookmarks_json", newArr.toString()).apply()
  end)
end

-- Custom Duain & Wazaif System (v6.0)
local function getCustomDuas()
  local raw = prefs.getString("custom_duas_json", "[]")
  local ok, arr = pcall(function() return JSONArray(raw) end)
  if ok and arr then return arr end
  return JSONArray()
end

local function saveCustomDuasArray(arr)
  pcall(function()
    editor.putString("custom_duas_json", arr.toString()).apply()
  end)
end

local function openCustomDuainWazaif()
  showOverlayDialog("Custom Duain & Wazaif", function(body, c, dlg)
    local btnAdd = createStyledButton("+ Add New Dua / Wazifa", c.accent, c.btnText)
    btnAdd.setOnClickListener(View.OnClickListener{
      onClick = function()
        local form = LinearLayout(ctx)
        form.setOrientation(LinearLayout.VERTICAL)
        form.setPadding(20, 12, 20, 12)

        local etTitle = EditText(ctx)
        etTitle.setHint("Title (e.g. Subah Ka Wazifa / Rizq Ki Dua)")
        form.addView(etTitle)

        local etText = EditText(ctx)
        etText.setHint("Dua / Wazifa Text (Arabic / Urdu)")
        etText.setMinLines(3)
        form.addView(etText)

        local aDlg = newJieshuoDialog("Add Custom Dua / Wazifa")
        aDlg.setView(form)
        aDlg.setPositiveButton("Save", DialogInterface.OnClickListener{
          onClick = function()
            local tVal = trimStr(etTitle.getText().toString())
            local xVal = trimStr(etText.getText().toString())
            if tVal == "" or xVal == "" then
              showToast("Please enter both title and text")
              return
            end
            local arr = getCustomDuas()
            local obj = JSONObject()
            obj.put("title", tVal)
            obj.put("text", xVal)
            arr.put(obj)
            saveCustomDuasArray(arr)
            showToast("Saved Custom Dua / Wazifa")
            safeDismissDialog(dlg)
            openCustomDuainWazaif()
          end
        })
        aDlg.setNegativeButton("Cancel", nil)
        pcall(function() aDlg.show() end)
      end
    })
    body.addView(btnAdd)

    local arr = getCustomDuas()
    if arr.length() == 0 then
      local tvEmpty = TextView(ctx)
      tvEmpty.setText("No custom Duain or Wazaif added yet. Tap above to save your personal Duain and Wazaif.")
      tvEmpty.setTextColor(c.subtext)
      tvEmpty.setTextSize(16)
      body.addView(tvEmpty)
      return
    end

    for i = arr.length() - 1, 0, -1 do
      local idx = i
      local okIt, itemObj = pcall(function() return arr.getJSONObject(idx) end)
      if okIt and itemObj then
        local curTitle = itemObj.optString("title", "Custom Dua")
        local curText = itemObj.optString("text", "")

        local card = createCardContainer(c)
        local tvT = TextView(ctx)
        tvT.setText(curTitle)
        tvT.setTextColor(c.accent)
        tvT.setTextSize(17)
        tvT.setTypeface(nil, Typeface.BOLD)
        card.addView(tvT)

        local tvB = TextView(ctx)
        tvB.setText("\n" .. curText)
        tvB.setTextColor(c.text)
        tvB.setTextSize(savedFontSize)
        card.addView(tvB)

        local btnListen = createStyledButton("Listen (TTS)", c.accent, c.btnText)
        btnListen.setOnClickListener(View.OnClickListener{
          onClick = function() speakUrduTTS(curTitle .. ". " .. curText, nil) end
        })
        card.addView(btnListen)

        local btnEdit = createStyledButton("Edit", c.bg, c.text)
        btnEdit.setOnClickListener(View.OnClickListener{
          onClick = function()
            local form = LinearLayout(ctx)
            form.setOrientation(LinearLayout.VERTICAL)
            form.setPadding(20, 12, 20, 12)

            local etTitle = EditText(ctx)
            etTitle.setText(curTitle)
            form.addView(etTitle)

            local etText = EditText(ctx)
            etText.setText(curText)
            etText.setMinLines(3)
            form.addView(etText)

            local eDlg = newJieshuoDialog("Edit Custom Dua / Wazifa")
            eDlg.setView(form)
            eDlg.setPositiveButton("Update", DialogInterface.OnClickListener{
              onClick = function()
                local tVal = trimStr(etTitle.getText().toString())
                local xVal = trimStr(etText.getText().toString())
                if tVal == "" or xVal == "" then
                  showToast("Title and text cannot be empty")
                  return
                end
                local updated = JSONObject()
                updated.put("title", tVal)
                updated.put("text", xVal)
                pcall(function() arr.put(idx, updated) end)
                saveCustomDuasArray(arr)
                showToast("Updated")
                safeDismissDialog(dlg)
                openCustomDuainWazaif()
              end
            })
            eDlg.setNegativeButton("Cancel", nil)
            pcall(function() eDlg.show() end)
          end
        })
        card.addView(btnEdit)

        local btnCopy = createStyledButton("Copy", c.bg, c.text)
        btnCopy.setOnClickListener(View.OnClickListener{
          onClick = function() copyToClipboard(curTitle .. "\n\n" .. curText) end
        })
        card.addView(btnCopy)

        local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
        btnShare.setOnClickListener(View.OnClickListener{
          onClick = function() shareOnWhatsApp(curTitle .. "\n\n" .. curText .. "\n\nShared via Islamic Hub Pro") end
        })
        card.addView(btnShare)

        local btnBm = createStyledButton("Save to Bookmarks", c.bg, c.text)
        btnBm.setOnClickListener(View.OnClickListener{
          onClick = function() saveBookmark(curTitle, curText, "Custom") end
        })
        card.addView(btnBm)

        local btnDel = createStyledButton("Delete", c.bg, c.text)
        btnDel.setOnClickListener(View.OnClickListener{
          onClick = function()
            local newArr = JSONArray()
            for j = 0, arr.length() - 1 do
              if j ~= idx then
                pcall(function() newArr.put(arr.getJSONObject(j)) end)
              end
            end
            saveCustomDuasArray(newArr)
            showToast("Deleted")
            safeDismissDialog(dlg)
            openCustomDuainWazaif()
          end
        })
        card.addView(btnDel)

        body.addView(card)
      end
    end
  end)
end

-- Paragraph-by-Paragraph Reader (Used for 25 Ambiya Ke Qissay & 22 Seerah-un-Nabi Topics)
local function openParagraphStoryReader(sectionTitle, entryTitle, paragraphs, bookmarkCategory, resumePrefix)
  if not paragraphs or #paragraphs == 0 then
    showToast("No content available")
    return
  end
  local pIdx = prefs.getInt(resumePrefix .. "_pidx", 1)
  if pIdx < 1 or pIdx > #paragraphs then pIdx = 1 end

  showOverlayDialog(entryTitle, function(body, c)
    local card = createCardContainer(c)
    local tvStep = TextView(ctx)
    tvStep.setTextSize(15)
    tvStep.setTextColor(c.accent)
    tvStep.setTypeface(nil, Typeface.BOLD)
    card.addView(tvStep)

    local tvPara = TextView(ctx)
    tvPara.setTextSize(savedFontSize + 1)
    tvPara.setTextColor(c.text)
    tvPara.setPadding(0, 14, 0, 14)
    card.addView(tvPara)
    body.addView(card)

    local btnPrev = createStyledButton("Previous Paragraph", c.card, c.text)
    local btnNext = createStyledButton("Next Paragraph", c.accent, c.btnText)
    local btnJumpPara = createStyledButton("Jump to Paragraph (1 - " .. tostring(#paragraphs) .. ")", c.card, c.text)
    local btnListen = createStyledButton("Listen Paragraph (TTS)", c.accent, c.btnText)
    local btnStop = createStyledButton("Stop Voice", c.card, c.text)
    local btnCopy = createStyledButton("Copy Paragraph", c.card, c.text)
    local btnCopyAll = createStyledButton("Copy Full Topic (" .. tostring(#paragraphs) .. " Paras)", c.card, c.text)
    local btnShare = createStyledButton("Share Paragraph on WhatsApp", c.card, c.text)
    local btnBookmark = createStyledButton("Bookmark Paragraph", c.card, c.text)

    body.addView(btnPrev)
    body.addView(btnNext)
    body.addView(btnJumpPara)
    body.addView(btnListen)
    body.addView(btnStop)
    body.addView(btnCopy)
    body.addView(btnCopyAll)
    body.addView(btnShare)
    body.addView(btnBookmark)

    local function updateParaView()
      if pIdx < 1 then pIdx = 1 end
      if pIdx > #paragraphs then pIdx = #paragraphs end
      local paraText = tostring(paragraphs[pIdx] or "")
      tvStep.setText(sectionTitle .. " | Paragraph " .. tostring(pIdx) .. " of " .. tostring(#paragraphs))
      tvPara.setText(paraText)
      btnJumpPara.setText("Jump to Paragraph (" .. tostring(pIdx) .. "/" .. tostring(#paragraphs) .. ")")
      pcall(function()
        editor.putInt(resumePrefix .. "_pidx", pIdx).apply()
      end)
    end

    btnPrev.setOnClickListener(View.OnClickListener{
      onClick = function()
        if pIdx > 1 then
          stopAllAudio()
          pIdx = pIdx - 1
          updateParaView()
        else
          showToast("First paragraph")
        end
      end
    })

    btnNext.setOnClickListener(View.OnClickListener{
      onClick = function()
        if pIdx < #paragraphs then
          stopAllAudio()
          pIdx = pIdx + 1
          updateParaView()
        else
          showToast("Last paragraph")
        end
      end
    })

    btnJumpPara.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(ctx)
        input.setHint("Enter paragraph number (1 - " .. tostring(#paragraphs) .. ")")
        input.setInputType(2)
        local jDlg = newJieshuoDialog("Jump to Paragraph")
        jDlg.setView(input)
        jDlg.setPositiveButton("Go", DialogInterface.OnClickListener{
          onClick = function()
            local num = tonumber(input.getText().toString())
            if num and num >= 1 and num <= #paragraphs then
              stopAllAudio()
              pIdx = math.floor(num)
              updateParaView()
            else
              showToast("Enter number between 1 and " .. tostring(#paragraphs))
            end
          end
        })
        jDlg.setNegativeButton("Cancel", nil)
        pcall(function() jDlg.show() end)
      end
    })

    btnListen.setOnClickListener(View.OnClickListener{
      onClick = function()
        speakUrduTTS(tostring(paragraphs[pIdx] or ""), nil)
      end
    })

    btnStop.setOnClickListener(View.OnClickListener{
      onClick = function() stopAllAudio() end
    })

    btnCopy.setOnClickListener(View.OnClickListener{
      onClick = function()
        local paraText = tostring(paragraphs[pIdx] or "")
        copyToClipboard(entryTitle .. " (Paragraph " .. pIdx .. "/" .. #paragraphs .. ")\n\n" .. paraText)
      end
    })

    btnCopyAll.setOnClickListener(View.OnClickListener{
      onClick = function()
        copyToClipboard(entryTitle .. "\n\n" .. table.concat(paragraphs, "\n\n"), entryTitle)
      end
    })

    btnShare.setOnClickListener(View.OnClickListener{
      onClick = function()
        local paraText = tostring(paragraphs[pIdx] or "")
        shareOnWhatsApp(entryTitle .. " (Paragraph " .. pIdx .. "/" .. #paragraphs .. ")\n\n" .. paraText .. "\n\nShared via Islamic Hub Pro")
      end
    })

    btnBookmark.setOnClickListener(View.OnClickListener{
      onClick = function()
        local paraText = tostring(paragraphs[pIdx] or "")
        saveBookmark(entryTitle .. " - Para " .. pIdx .. "/" .. #paragraphs, paraText, bookmarkCategory)
      end
    })

    updateParaView()
  end)
end

-- 25 Ambiya Ke Qissay (Strictly 25 Prophets, Paragraph-by-Paragraph)
local AMBIYA_STORIES = {
  {
    name = "1. Hazrat Adam (A.S.)",
    paras = {
      "Hazrat Adam (A.S.) insaniyat ke pehle insaan aur silsila-e-nabuwat ke pehle Nabi hain, jinhein Allah Ta'ala ne apni qudrat aur hikmat se paida farmaya.",
      "Quran-e-Majeed mein Allah Ta'ala ne farmaya ke woh zameen mein ek khalifa (naib) banane wale hain, jo haq, insaf, aur ibadat ke saath zimmedari nibhayega.",
      "Jab Allah ne zameen mein khalifa banane ka irada zahir farmaya to farishton ne adab ke saath arz kiya ke kya tu aise ko banayega jo zameen mein fasad phailayega aur khoon bahayega, jabke hum teri hamd aur taqdees bayan karte hain.",
      "Allah Ta'ala ne farishton ko jawab diya ke 'Main woh jaanta hoon jo tum nahi jaante', jis se zahir hua ke insani takhleeq mein aisi hikmaten posheeda hain jo abhi samne aani hain.",
      "Hazrat Adam (A.S.) ki takhleeq ka madda zameen ki mitti thi, jisme mukhtalif rangon aur khususiyaat ki mitti shamil thi, is liye aulad-e-Adam mein bhi mukhtalif rang aur mizaj paaye jate hain.",
      "Allah Ta'ala ne apne haath se (ya khaas qudrat-e-kamila se) Hazrat Adam (A.S.) ki takhleeq farmayi aur un mein apni taraf se rooh phoonki.",
      "Rooh phoonke jaane ke baad Hazrat Adam (A.S.) ne chheenk li aur Allah ke ilham se 'Alhamdulillah' kaha, jis par Rab ne farmaya: 'Yarhamuka Rabbuka' (tujh par tera Rab rehem farmaye).",
      "Allah Ta'ala ne Hazrat Adam (A.S.) ko tamaam cheezon ke naam sikhaaye, yani unhein ilm, samajh, aur ma'rifat ki woh qudrat di jo farishton ko nahi di gayi thi.",
      "Phir Allah ne un cheezon ke naam farishton ke samne pesh kiye aur farmaya ke agar tum sachay ho to mujhe inke naam batao.",
      "Farishton ne apni bargah mein tasleem kiya: 'Subhanaka la ilma lana illa ma allamtana' — aye Allah, tu paak hai, humein utna hi ilm hai jitna tune humein sikhaya hai.",
      "Iske baad Allah ne Hazrat Adam (A.S.) se farmaya ke woh farishton ko un cheezon ke naam batayein, aur jab unhon ne naam bata diye to insani ilm ki fazilat wazeh ho gayi.",
      "Allah ne farishton ko hukam diya ke Hazrat Adam (A.S.) ko sajda karo, to tamaam farishton ne Allah ke hukam ki ta'meel mein sajda kiya.",
      "Sirf Iblis ne takabbur aur zidd ki wajah se sajda karne se inkar kiya aur apne aap ko mitti se bane hue insaan se behtar samajhne laga.",
      "Allah ne Iblis se poocha ke kis cheez ne tujhe rok diya ke tu us hasti ko sajda kare jise maine apne haath se banaya, kya tune takabbur kiya ya tu un mein hai jo unche martbe wale hain.",
      "Iblis ne apni ghalat qiyas-arai pesh karte hue kaha: 'Ana khairun minhu khalaqtani min narin wa khalaqtahu min tin' — main is se behtar hoon, tune mujhe aag se paida kiya aur ise mitti se.",
      "Yeh pehla takabbur tha jisne Iblis ko rehmat-e-ilahi se door kiya aur us par mardoodiyat aur lanat ka faisla saabit hua.",
      "Iblis ne Allah se qiyamat ke din tak mohlat mangi taake woh aulad-e-Adam ko gumrah kar sake, aur Allah ne use uski aazmaish ke daire mein mohlat di.",
      "Iblis ne dhamki di ke woh aulad-e-Adam ke samne, peechay, daayein, aur baayein har taraf se aakar unhein gherega aur unmein se aksar ko shukr-guzar nahi payega.",
      "Iske muqable mein Allah Ta'ala ne wazeh farmaya ke mere mukhlis bandon par Iblis ka koi zor nahi chalega.",
      "Hazrat Adam (A.S.) aur unki rafeeqa-e-hayat Hazrat Hawwa ko jannat mein rehne aur wahan ki ne'maton se ba-faraghat khane peene ki ijazat di gayi.",
      "Jannat mein har jagah khane peene ki khuli chhoot thi, siwaye ek khaas darakht ke jiske qareeb jaane se Allah ne mana farmaya tha.",
      "Allah ne farmaya ke is darakht ke qareeb na jaana, warna tum zaalimon mein se ho jaoge.",
      "Shaitan ne jannat mein bhi dhoka dene aur ghaflat mein daalne ki koshish ki aur unhein yeh yaqeen dilane ki koshish ki ke is darakht ka phal khane se hamesha rehne ya farishta banne ka darja mil sakta hai.",
      "Shaitan ne jhooti qasmen kha kar yeh zahir kiya ke woh unka khair-khwah aur naseehat karne wala hai.",
      "Aakhir-kar us darakht se kha lene ki laghzish sarzad hui, aur dono ke samne unka libas-e-jannat (ya satr ka parda) zahir ho gaya.",
      "Dono ne jannat ke darakhton ke patton se apna satr dhanpne ki koshish ki aur apni ghalati par nihayat sharminda aur nidamat-zada hue.",
      "Yahan insani fitrat ka ek bohot bara sabq samne aata hai ke ghalati ke baad chhupane ya zid karne ke bajaye foran Allah ki taraf ruju karna chahiye.",
      "Hazrat Adam (A.S.) aur Hazrat Hawwa ne baghair kisi bahane ke apni laghzish ka iqrar kiya aur Rab ke huzoor girya-o-zari ki.",
      "Quran ne unki woh mashhoor dua mehfooz farmayi: 'Rabbana zalamna anfusana wa in lam taghfir lana wa tarhamna lanakunanna minal khasirin'.",
      "Is dua ka matlab hai: 'Aye hamare Rab! Humne apni jaanon par zulm kiya, aur agar tu humein na bakhshe aur hum par rehem na farmaye to hum yaqeenan nuqsan uthane walon mein se ho jayenge.'",
      "Allah Ta'ala ne Hazrat Adam (A.S.) ko chand kalimaat sikhaaye (tauba ke alfaaz), jin ke zariye unhon ne maafi mangi aur Allah ne unki tauba qubool farmai.",
      "Allah Ta'ala 'Tawwab' (bohot zyada tauba qubool karne wala) aur 'Rahim' (nihayat meherban) hai, is liye usne unhein maaf farma diya.",
      "Phir Allah ne hukam diya ke tum sab (Adam, Hawwa, aur Shaitan) zameen par utar jao, aur har ek doosre ka dushman rahega.",
      "Zameen par aane ke baad bhi Allah ne unhein be-sahar nahi chhora balkay farmaya ke jab bhi meri taraf se koi hidayat aaye to jo meri hidayat ki pairawi karega use na koi khauf hoga aur na koi gham.",
      "Aur jo meri hidayat se munh morega uske liye tang aur mushkil zindagi hogi aur qiyamat ke din use andha kar ke uthaya jayega.",
      "Hazrat Adam (A.S.) ne zameen par aakar ibadat, khidmat, aur aulad ki tarbiyat ka aaghaz kiya.",
      "Aap ke do betay Habeel aur Qabeel ka waqia Quran mein zikr hua hai, jo qurbani, hasad, aur na-haq qatl ki pehli misal hai.",
      "Habeel ne khalis niyyat se behtareen maal ki qurbani pesh ki jo qubool hui, jabke Qabeel ne na-pasandida cheez pesh ki aur qubool na hone par hasad mein mubtila hua.",
      "Qabeel ne apne bhai ko qatal kar diya aur us waqt woh hairan hua ke is laash ka kya kare, phir Allah ne ek kauwa bheja jo zameen khod kar apna hissa dafan karne ka tareeqa dikhata tha.",
      "Hazrat Adam (A.S.) ne is waqie par sakht gham aur ranj ka izhar kiya, kyunke aulad ke darmiyan yeh pehli badi tabahi thi.",
      "Hazrat Adam (A.S.) ke baad unki aulad mein Hazrat Shees (A.S.) aur deegar nek log aaye jinhone tauheed aur deen ki shama roshan rakhi.",
      "Har daur mein insaan ko do raaston ka samna raha: ek raasta Allah ki itaat, shukr, aur tauba ka, aur doosra raasta Shaitan ki pairawi aur ghaflat ka.",
      "Hazrat Adam (A.S.) ki zindagi humein sikhati hai ke insaan khata ka putla zaroor hai, lekin behtareen khatakar woh hain jo foran tauba aur islah karte hain.",
      "Aap ki seerat mein insaniyat ki izzat, ilm ki ahmiyat, aur Allah par mukammal tawakkul ka paigham mojood hai.",
      "Jab bhi momin koi gunah ya kotahi kar baithe to Hazrat Adam (A.S.) ki tarah mayus hone ke bajaye Allah ki rehmat se maafi mangni chahiye.",
      "Zameen par aabadi aur tamaddun ki pehli buniyad Hazrat Adam (A.S.) ke daur mein rakhi gayi, jahan zaban, ilm, aur ibadat ne parwan charha.",
      "Quran-e-Majeed mein mukhtalif jagahon par Hazrat Adam (A.S.) ka zikr aakar insaan ko uski asal (mitti aur rooh) yaad dilata hai taake woh takabbur se bache.",
      "Jis insaan ko apni asal aur apne Rab ki qudrat yaad rehti hai, woh zulm, ghamand, aur na-shukri se bach kar ek behtar insaan banta hai.",
      "Hazrat Adam (A.S.) ka qissa hamesha ke liye yeh paigham deta hai ke hidayat ka rasta itaat, tawazu, aur sachchi tauba se khulta hai.",
      "Allah Ta'ala hazrat Adam (A.S.) aur tamaam Ambiya-e-Kiram par apni rehmaten aur salamtiyan nazil farmaye. Ameen."
    }
  },
  {
    name = "2. Hazrat Idris (A.S.)",
    paras = {
      "Hazrat Idris (A.S.) qadim Ambiya-e-Kiram mein se hain jin ka zikr Quran-e-Majeed mein siddiq aur nabi ke laqab se aaya hai.",
      "Aap nihayat sachay, ibadat guzar, aur ilm-o-hikmat se aarasta thay.",
      "Allah Ta'ala ne aap ko buland maqam ata farmaya aur aap ne apni qaum ko tauheed aur nek amal ki dawat di."
    }
  },
  {
    name = "3. Hazrat Nuh (A.S.)",
    paras = {
      "Hazrat Nuh (A.S.) ko but-parasti aur gumrahi mein doobi qaum ki taraf bheja gaya. Aap ne 950 saal tak raat-din tauheed ki dawat di.",
      "Qaum ki aksariyat ne mazak uraya aur mukhalifat ki, jabke thore se iman walon ne aap ka saath diya.",
      "Jab qaum ke kufr aur zulm ki inteha ho gayi to Allah ke hukam se aap ne ek azeem kashti tayar ki.",
      "Toofan-e-Nuh aaya aur iman walon aur har joray ke saath kashti bach gayi, jabke na-farman toofan mein gharq hue."
    }
  },
  {
    name = "4. Hazrat Hud (A.S.)",
    paras = {
      "Hazrat Hud (A.S.) qaum-e-Aad ki taraf mab'oos hue jo taqatwar jismon aur buland imaraton par fakhr karti thi.",
      "Aap ne unhein sirf ek Allah ki ibadat aur shukr-guzari ki dawat di, lekin unhon ne sarkashi ki.",
      "Aakhir-kar ek sakht aur tabah-kun aandhi ke zariye sarkash qaum ka anjam samne aaya aur iman walon ko bachaya gaya."
    }
  },
  {
    name = "5. Hazrat Salih (A.S.)",
    paras = {
      "Hazrat Salih (A.S.) qaum-e-Thamud ki taraf bheje gaye jo paharon ko tarash kar ghar banati thi.",
      "Unke mutalibe par Allah Ta'ala ne ek mojza-numa oontni paida farmai aur hukam diya ke use nuqsan na pohanchaya jaye.",
      "Qaum ke badbakhton ne oontni ko qatal kar diya aur nabi ko chalengh kiya, jis ke baad un par azaab nazil hua."
    }
  },
  {
    name = "6. Hazrat Ibrahim (A.S.)",
    paras = {
      "Hazrat Ibrahim (A.S.) ko Khalilullah kaha jata hai. Aap ne apne walid aur qaum ke samne but-parasti ke batil hone ki wazeh daleelen pesh keen.",
      "Jab qaum ne aap ko aag mein daala to Allah ke hukam se aag thandi aur salamat ho gayi.",
      "Aap ne hijrat ki, baitullah ki tameer mein Hazrat Ismail (A.S.) ke saath hissa liya, aur azeem qurbani aur tasleem-e-raza ki misal qaim ki."
    }
  },
  {
    name = "7. Hazrat Lut (A.S.)",
    paras = {
      "Hazrat Lut (A.S.) Hazrat Ibrahim (A.S.) ke bhatijay aur nabi thay, jinhein Sodom ke ilaqay ki qaum ki taraf bheja gaya.",
      "Woh qaum behayai aur fitrat ke khilaf buraiyon mein mubtila thi. Hazrat Lut (A.S.) ne unhein barha samjhaya aur pakizgi ki dawat di.",
      "Jab unhon ne islah se inkar kiya to subah ke waqt Allah ke farishton ke zariye azaab aaya aur nek log bacha liye gaye."
    }
  },
  {
    name = "8. Hazrat Ismail (A.S.)",
    paras = {
      "Hazrat Ismail (A.S.) Hazrat Ibrahim (A.S.) ke sahibzada aur nabi thay. Bachpan mein jab walida ke saath wadi-e-Makkah mein chhoray gaye to sabr o yaqeen ka aalam tha.",
      "Zamzam ka chashma jaari hua aur wahin aabadi aur barakat ka aaghaz hua.",
      "Qurbani ke waqt baap-bete dono ne Allah ke hukam ke aage sar jhuka diya, aur baad mein dono ne mil kar Kaaba ki deewaren buland keen."
    }
  },
  {
    name = "9. Hazrat Ishaq (A.S.)",
    paras = {
      "Hazrat Ishaq (A.S.) ki basharat farishton ne Hazrat Ibrahim (A.S.) aur Bibi Sarah ko burhapay mein di thi.",
      "Aap bhi nabi aur saleh shakhsiyat thay, jin ki nasal se aage chal kar kai Ambiya-e-Kiram mab'oos hue."
    }
  },
  {
    name = "10. Hazrat Yaqub (A.S.)",
    paras = {
      "Hazrat Yaqub (A.S.) ka laqab Israeel tha. Aap ne barha sabr aur Allah par bharose ki azeem misal pesh ki.",
      "Apne pyare betay Hazrat Yusuf (A.S.) ki judai mein barson sabr-e-jameel ikhtiyar kiye rakha aur kabhi Allah ki rehmat se mayus na hue."
    }
  },
  {
    name = "11. Hazrat Yusuf (A.S.)",
    paras = {
      "Hazrat Yusuf (A.S.) ne bachpan mein khwab dekha ke gyarah sitaray, sooraj aur chaand unhein sajda kar rahe hain.",
      "Bhaiyon ki hasad ke baad aap kunwen mein daale gaye, phir Misr pohnche, jahan pak-damani aur aazmaishon ke baad qaid ka samna bhi karna para.",
      "Khwab ki tabeer aur amanatdari ki wajah se aap ko Misr ke khazanon ka ikhtiyar mila, aur aakhir-kar walid aur bhaiyon se mukammal milap aur maaf-o-darguzar ka manzar samne aaya."
    }
  },
  {
    name = "12. Hazrat Shuaib (A.S.)",
    paras = {
      "Hazrat Shuaib (A.S.) Madyan ki qaum ki taraf bheje gaye jo naap-tol mein kami aur ma'ashi be-imani karti thi.",
      "Aap ne khateebana andaaz mein unhein Allah ki ibadat, adl, aur haq-talafi se bachne ki nasihat ki."
    }
  },
  {
    name = "13. Hazrat Ayyub (A.S.)",
    paras = {
      "Hazrat Ayyub (A.S.) shukr aur sabr ka behtareen namoona thay. Sakht bimari aur maal-o-asbab ke nuqsan ke bawajood aap ki zaban par shikwa nahi aaya.",
      "Aap ne adab ke saath apne Rab ko pukara to Allah ne unki takleef door farmai aur pehle se zyada khair-o-barkat ata farmai."
    }
  },
  {
    name = "14. Hazrat Dhul-Kifl (A.S.)",
    paras = {
      "Hazrat Dhul-Kifl (A.S.) ka zikr Quran-e-Majeed mein sabr karne walon aur nek bandon mein aaya hai.",
      "Aap ne apni zimmedariyon aur ehd ko poori sanjidgi aur sabr ke saath nibhaya."
    }
  },
  {
    name = "15. Hazrat Musa (A.S.)",
    paras = {
      "Hazrat Musa (A.S.) Kalimullah hain. Firaun ke zulm ke daur mein Allah ne unhein bachaya aur parwarish ka intezam farmaya.",
      "Wadi-e-Tuwa mein nabuwat aur asaa samet mojzat mile, aur Firaun ke samne haq ka paigham rakhne ka hukam mila.",
      "Bani Israel ko Firaun ki ghulami se nikal kar bahr-e-qulzum paar karaya gaya, aur Kohe-Tur par Taurat aur hidayat ke ahkam ata hue."
    }
  },
  {
    name = "16. Hazrat Harun (A.S.)",
    paras = {
      "Hazrat Harun (A.S.) Hazrat Musa (A.S.) ke bhai aur muawin nabi thay. Hazrat Musa (A.S.) ki dua par Allah ne unhein quwwat aur madadgar banaya.",
      "Woh fasih-ul-lisan aur narm-mizaj thay, aur Firaun ke darbar aur qaum ki islah mein shana-ba-shana khare rahe."
    }
  },
  {
    name = "17. Hazrat Dawud (A.S.)",
    paras = {
      "Hazrat Dawud (A.S.) nabi bhi thay aur badshah bhi. Allah ne unhein Zaboor ata farmayi, awaz mein dilkashi di, aur loha narm karne ka mojza diya.",
      "Woh adl-o-insaf se faisle karte, rozon aur ibadat ka ehtamam karte, aur apne haath ki kamai se guzara karte thay."
    }
  },
  {
    name = "18. Hazrat Sulaiman (A.S.)",
    paras = {
      "Hazrat Sulaiman (A.S.) Hazrat Dawud (A.S.) ke sahibzada, nabi aur azeem hukmaran thay.",
      "Allah ne unhein hawa, jinnat, aur parindon/janwaron ki boli samajhne ki khaas qudrat aur azeem saltanat ata farmai, jis par woh hamesha Allah ka shukr ada karte thay."
    }
  },
  {
    name = "19. Hazrat Ilyas (A.S.)",
    paras = {
      "Hazrat Ilyas (A.S.) ne apni qaum ko 'Ba'l' namak but ki parastish chhor kar akele Allah ki ibadat ki dawat di.",
      "Aap ke zikr ke saath salamti aur izzat ka paigham aaya hai."
    }
  },
  {
    name = "20. Hazrat Al-Yasa (A.S.)",
    paras = {
      "Hazrat Al-Yasa (A.S.) Bani Israel ke aham Ambiya mein se hain, jin ka zikr Quran mein ikhtiyar aur fazilat walon ke saath aaya hai.",
      "Aap ne apne pehle aanay wale Ambiya ki dawat aur shariat ko aage barhaya."
    }
  },
  {
    name = "21. Hazrat Yunus (A.S.)",
    paras = {
      "Hazrat Yunus (A.S.) ko Ninawa ki badi aabadi ki taraf bheja gaya. Qaum ke rawayye aur aazmaish ke dauran aap samundar aur machli ke waqie se guzray.",
      "Andheron mein aap ne yeh dua parhi: 'La ilaha illa anta subhanaka inni kuntu minaz zalimin'. Allah ne tauba qubool ki aur qaum ko bhi iman aur hidayat naseeb hui."
    }
  },
  {
    name = "22. Hazrat Zakariya (A.S.)",
    paras = {
      "Hazrat Zakariya (A.S.) Bait-ul-Muqaddas mein ibadat aur Hazrat Maryam (R.A.) ki khidmat aur kafalat ke zimmedar thay.",
      "Burhapay aur bandh-pan ke bawajood unhon ne posheeda awaaz mein Allah se nek janashin ki dua ki, jo qubool hui."
    }
  },
  {
    name = "23. Hazrat Yahya (A.S.)",
    paras = {
      "Hazrat Yahya (A.S.) Hazrat Zakariya (A.S.) ke betay aur nabi thay. Bachpan hi mein unhein hikmat aur samajh ata ki gayi.",
      "Woh nihayat parhezgar, narm-dil, aur walidain ke saath husn-e-sulook karne wale thay."
    }
  },
  {
    name = "24. Hazrat Isa (A.S.)",
    paras = {
      "Hazrat Isa (A.S.) Hazrat Maryam (R.A.) ke sahibzada aur baghair walid ke paidaish ka azeem mojza hain.",
      "Unhein Injeel aur wazeh nishaniyan ata keen gayin, aur Bani Israel ko Allah ki bandagi aur akhlaq ki dawat di. Allah ne unhein aasmanon par utha liya."
    }
  },
  {
    name = "25. Khatam-un-Nabiyyin Hazrat Muhammad (S.A.W.)",
    paras = {
      "Hazrat Muhammad (S.A.W.) aakhri Nabi aur Rasool hain, jinhein Allah Ta'ala ne 'Rahmatul-lil-Alamin' bana kar bheja.",
      "Aap par Quran-e-Majeed nazil hua, jo qiyamat tak aane walon ke liye mukammal hidayat aur roshni hai.",
      "Aap ki seerat, akhlaq, adl, aur dawat ne insani tareekh ko badal diya, aur aap ke baad koi nabi nahi aayega."
    }
  }
}

local function openAmbiyaStoriesSection()
  showOverlayDialog("Ambiya Ke Qissay (25 Ambiya)", function(body, c)
    local names = {}
    for _, st in ipairs(AMBIYA_STORIES) do
      table.insert(names, st.name)
    end

    local lastIdx = prefs.getInt("ambiya_last_idx", 0)
    if lastIdx >= 1 and lastIdx <= #AMBIYA_STORIES then
      local btnRes = createStyledButton("Resume: " .. AMBIYA_STORIES[lastIdx].name, c.accent, c.btnText)
      btnRes.setOnClickListener(View.OnClickListener{
        onClick = function()
          local st = AMBIYA_STORIES[lastIdx]
          openParagraphStoryReader("Ambiya Ke Qissay", st.name, st.paras, "Ambiya", "ambiya_" .. tostring(lastIdx))
        end
      })
      body.addView(btnRes)
    end

    local lblSel = TextView(ctx)
    lblSel.setText("\nSelect from 25 Ambiya-e-Kiram:")
    lblSel.setTextColor(c.text)
    body.addView(lblSel)

    local sp = Spinner(ctx)
    sp.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, names))
    if lastIdx >= 1 and lastIdx <= #AMBIYA_STORIES then
      sp.setSelection(lastIdx - 1)
    end
    body.addView(sp)

    local btnOpen = createStyledButton("Open Story (Paragraph by Paragraph)", c.accent, c.btnText)
    btnOpen.setOnClickListener(View.OnClickListener{
      onClick = function()
        local idx = sp.getSelectedItemPosition() + 1
        local st = AMBIYA_STORIES[idx]
        if st then
          pcall(function() editor.putInt("ambiya_last_idx", idx).apply() end)
          openParagraphStoryReader("Ambiya Ke Qissay", st.name, st.paras, "Ambiya", "ambiya_" .. tostring(idx))
        end
      end
    })
    body.addView(btnOpen)

    for idx, st in ipairs(AMBIYA_STORIES) do
      local card = createCardContainer(c)
      local tvT = TextView(ctx)
      tvT.setText(st.name .. " (" .. tostring(#st.paras) .. " Paragraphs)")
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local btnRead = createStyledButton("Read Paragraph by Paragraph", c.bg, c.text)
      btnRead.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("ambiya_last_idx", idx).apply() end)
          openParagraphStoryReader("Ambiya Ke Qissay", st.name, st.paras, "Ambiya", "ambiya_" .. tostring(idx))
        end
      })
      card.addView(btnRead)
      body.addView(card)
    end
  end)
end

-- Seerah-un-Nabi ﷺ (22 Complete Chronological & Thematic Topics, Paragraph-by-Paragraph)
local SEERAH_TOPICS = {
  {
    title = "1. Arab Ka Muashrati, Mazhabi Aur Siyasi Pas-e-Manzar",
    paras = {
      "Nabuwat se pehle jazira-numa Arab qabaili nizam ke tehat chalta tha, jahan har qabila apni asabiyat aur tahaffuz ko sab se ahem samajhta tha.",
      "Mazhabi taur par aksar log but-parasti mein mubtila thay, jabke muashray mein kamzoron, yateemon, aur khawateen ke huqooq pamaal hote thay.",
      "Is pur-ashob pas-e-manzar mein ek aisi hidayat aur nizam ki zaroorat thi jo insaniyat ko haq, adl, aur tauheed ki taraf laye."
    }
  },
  {
    title = "2. Aam-ul-Feel Aur Wiladat-e-Ba-Sa'adat",
    paras = {
      "Nabi Kareem ﷺ ki wiladat se qareeb Abrahah ne Kaaba dhane ke liye lashkar bheja, lekin Allah ke hukam se ababeel parindon ke zariye uski fauj nakaam aur tabah hui.",
      "Usi saal (Aam-ul-Feel) mein Rabi-ul-Awwal ke mubarak mahine mein Hazrat Abdullah aur Hazrat Amina ke ghar Khatam-un-Nabiyyin Hazrat Muhammad ﷺ ki wiladat hui.",
      "Aap ki aamad ne duniya mein noor, aman, aur hidayat ke naye daur ki buniyad rakhi."
    }
  },
  {
    title = "3. Bachpan, Halima Sa'diya Aur Parwarish",
    paras = {
      "Arab ki riwayat ke mutabiq doodh pilane ke liye aap ko Banu Sa'd ki Hazrat Halima Sa'diya (R.A.) ke supurd kiya gaya.",
      "Aap ke aane se unke ghar, rizq, aur sawari mein barakat zahir hui, aur wahin shaqq-e-sadr ka ahem waqia bhi pesh aaya.",
      "Chhe saal ki umar mein walida ka inteqal hua to dada Hazrat Abdul Muttalib ne, aur unke baad chacha Hazrat Abu Talib ne shafqat se parwarish ki."
    }
  },
  {
    title = "4. Jawani, Tijarat Aur Hilf-ul-Fudul",
    paras = {
      "Jawani mein aap ne tijarat ko ikhtiyar kiya aur Sham ke tijarti safar mein aap ki diyanatdari aur behtareen akhlaq sab par zahir hue.",
      "Makkah mein mazloomon ke insaf ke liye 'Hilf-ul-Fudul' namak muahida hua jis mein aap ne barh-charh kar hissa liya aur farmaya ke aaj bhi aisi dawat mile to labbaik kahoon ga."
    }
  },
  {
    title = "5. Sadiq o Ameen Ki Pehchan Aur Hajar-e-Aswad Ka Faisla",
    paras = {
      "Pure Makkah mein aap 'Sadiq' (sachay) aur 'Ameen' (amanatdar) ke naam se pehchane jate thay; mukhalif bhi apni amanaten aap ke paas rakhte thay.",
      "Jab Kaaba ki tameer-e-nau ke waqt Hajar-e-Aswad rakhne par qabail mein ikhtilaf barha to aap ne chadar ke zariye aisa insaf-pasand faisla kiya jis se sab mutmain ho gaye."
    }
  },
  {
    title = "6. B'asat Aur Ghar-e-Hira Mein Pehli Wahi",
    paras = {
      "Chalis saal ki umar ke qareeb aap aksar Ghar-e-Hira mein tanhai aur fikr-e-insaniyat ke saath waqt guzarte thay.",
      "Wahin Hazrat Jibreel (A.S.) ke zariye Surah Alaq ki pehli aayat nazil huin: 'Iqra' — parh apne Rab ke naam se jisne paida kiya.'",
      "Ghar wapas aakar Hazrat Khadija (R.A.) ne aap ko tasalli di aur aap ke aala akhlaq ki gawahi di."
    }
  },
  {
    title = "7. Dawat-e-Islam Ka Aaghaz (Dawat-e-Sirri)",
    paras = {
      "Ibtida mein dawat ka kaam qareebi ahbab aur bharose walon tak mehdood rakha gaya taake naye iman walon ki tarbiyat aur hifazat ho sake.",
      "Hazrat Khadija (R.A.), Hazrat Ali (R.A.), Hazrat Zaid bin Haritha (R.A.), aur Hazrat Abu Bakr Siddiq (R.A.) awal-een iman laane walon mein shamil thay."
    }
  },
  {
    title = "8. Dawat-e-Alaniya Aur Quraysh Ki Mukhalifat",
    paras = {
      "Allah ke hukam se aap ne Koh-e-Safa par jama ho kar khullam-khulla tauheed aur aakhirat ki dawat pesh ki.",
      "Quraysh ke sardaron ne apni sardari aur purane aqaid khatre mein dekh kar dawat ko rokne ki koshishen keen, lekin haq ki aawaz rukne wali na thi."
    }
  },
  {
    title = "9. Makki Daur Ki Aazmaishain Aur Hijrat-e-Habsha",
    paras = {
      "Musalmanon par zehni aur jismani sakhtiyan barhaye gayin, lekin sahaba (R.A.) ne sabr aur sabit-qadmi ki azeem misalen qaim keen.",
      "Zulm ki shiddat ke sabab do martaba Habsha ki taraf hijrat ki gayi jahan Najashi ke adil darbar mein musalmanon ne apna moqif wazeh kiya."
    }
  },
  {
    title = "10. Sha'b-e-Abi-Talib Aur Aam-ul-Huzn",
    paras = {
      "Banu Hashim ka mukammal muqata'a (social boycott) kiya gaya aur teen saal tak Sha'b-e-Abi-Talib mein sakht tangi ke bawajood iman ki roshni qaim rahi.",
      "Usi daur ke qareeb Hazrat Khadija (R.A.) aur Hazrat Abu Talib ka wisal hua, jis se aap ko shadeed sadma pohncha aur us saal ko 'Aam-ul-Huzn' kaha gaya."
    }
  },
  {
    title = "11. Isra Aur Mi'raj Ka Safar",
    paras = {
      "Gham ke is daur ke baad Allah ne aap ko raat ke ek hisse mein Masjid-e-Haram se Masjid-e-Aqsa aur wahan se aasmanon ki bulandiyon tak ka safar karaya.",
      "Is mubarak safar mein ummat ke liye panj waqt ki namaz ka azeem tohfa ata hua, jo momin ke liye mi'raj ki haisiyat rakhti hai."
    }
  },
  {
    title = "12. Bai'at-e-Aqabah Aur Hijrat-e-Madina",
    paras = {
      "Hajj ke mauqe par Madina (Yathrib) ke logon ne Islam qubool kiya aur Aqabah mein do ahem bai'aten keen, jin se Madina mein Islam ke phailne ki raah khuli.",
      "Jab Makkah mein qatl ki sazish tayar hui to Allah ke hukam se aap ne Hazrat Abu Bakr (R.A.) ke saath hijrat farmayi, Ghar-e-Saur mein thehre, aur salamat Madina Munawara pohnche."
    }
  },
  {
    title = "13. Madni Muashra: Masjid-e-Nabawi, Muwakhat Aur Meesaq-e-Madina",
    paras = {
      "Madina pohnch kar sab se pehle Masjid-e-Nabawi ki tameer hui jo ibadat, ilm, aur mashware ka markaz bani.",
      "Muhajir aur Ansar sahaba ke darmiyan 'Muwakhat' (bhai-chara) qaim kiya gaya, aur mukhtalif grohon ke saath aman-o-muahiday ke liye 'Meesaq-e-Madina' tay paya."
    }
  },
  {
    title = "14. Aham Ghazwat Aur Sulh-e-Hudaibiya",
    paras = {
      "Madni daur mein deen aur musalmanon ke difaa ke liye Ghazwa-e-Badr, Uhud, aur Khandaq jese aham marahil aaye jin mein sabr, ittehad, aur itaat ke azeem asbaq milay.",
      "Sulh-e-Hudaibiya zahir mein narm muahida lagti thi, lekin Quran ne use 'Fatah-e-Mubeen' qarar diya kyunke is se aman aur dawat ke darwaze khulay."
    }
  },
  {
    title = "15. Fatah-e-Makkah Aur Arab Mein Islam Ka Phailao",
    paras = {
      "Muahida shikanon ke khilaf 8 Hijri mein das hazar sahaba ke saath Makkah mein dakhil hue, aur kisi inteqam ke bajaye aam muafi ka elan kiya: 'Aaj tum par koi sarzanish nahi'.",
      "Kaaba ko buton se paak kiya gaya, aur iske baad poore Arab se qabail dar qabail Islam mein dakhil hone lage."
    }
  },
  {
    title = "16. Hajjat-ul-Wida, Akhlaq-e-Nabawi ﷺ Aur Wisal-e-Mubarak",
    paras = {
      "10 Hijri mein aap ne Hajjat-ul-Wida farmaya aur aakhri khutbe mein jaan, maal, izzat ke tahaffuz, sood ke khatme, aur insani barabari ka aalamgir paigham diya.",
      "Aap ke akhlaq Quran ki jhalak thay. 11 Hijri mein deen ki takmeel ke baad aap ka wisal-e-mubarak hua, aur aap ka paigham hamesha ke liye zinda raha."
    }
  },
  {
    title = "17. Azwaj-e-Mutahharat (R.A.) Aur Ahl-e-Bait (R.A.) Ka Zikr",
    paras = {
      "Ummat ki maon (Azwaj-e-Mutahharat) aur Ahl-e-Bait (R.A.) ne Nabi Kareem ﷺ ki gharelu zindagi, fiqh, aur ahadees ko aage pohanchane mein numayan kirdar ada kiya.",
      "Unka ehtiram aur mohabbat har momin ke dil mein ahem maqam rakhti hai."
    }
  },
  {
    title = "18. Khulafa-e-Rashideen (R.A.) Aur Ashara Mubashara Se Ta'aruf",
    paras = {
      "Hazrat Abu Bakr Siddiq, Hazrat Umar Farooq, Hazrat Uthman Ghani, aur Hazrat Ali (R.A.) ne Nabi Kareem ﷺ ke baad khilafat aur ummat ki rehnumai ke faraiz anjam diye.",
      "Ashara Mubashara woh dus jaleel-ul-qadr sahaba hain jinhein dunya hi mein jannat ki basharat di gayi."
    }
  },
  {
    title = "19. Nabi Kareem ﷺ Ki Duain Aur Rozmarra Zindagi Ke Aadaab",
    paras = {
      "Nabi Kareem ﷺ ki rozmarra zindagi mein sone, jaagne, khane, peene, ghar aane-jaane, aur har mushkil mein Allah se ruju karne ki mukammal rehnumai mojood hai.",
      "Aap ke aadaab insani zindagi ko barakat aur tarteeb bakhshte hain."
    }
  },
  {
    title = "20. Nabi Kareem ﷺ Ke Asma-e-Mubarak Aur Sifat",
    paras = {
      "Nabi Kareem ﷺ ke mubarak naamon mein Muhammad, Ahmad, Mahi, Hashir, aur Aqib jese asma shamil hain, jo aap ki shan aur risalat ki khusiyat bayan karte hain.",
      "Aap ki sift mein rahmat, shafqat, hilm, amanat, aur hidayat ki dawat numayan hain."
    }
  },
  {
    title = "21. Madina Munawara Ke Wufood Aur Islam Ki Dawat",
    paras = {
      "Fatah-e-Makkah ke baad mukhtalif ilaqon aur qabail ke wafad Madina Munawara hazir hote, Islam qubool karte, aur apne ilaqon mein deen ki taleem le kar jate.",
      "Is se dawat-e-deen ko naya farogh mila aur muashrati rabtay mazboot hue."
    }
  },
  {
    title = "22. Aakhri Ayyam Ki Nasihaten Aur Paigham-e-Ummat",
    paras = {
      "Aakhri ayyam mein bhi aap ne namaz, ghulamon/kamzoron ke huqooq, aur khair-khwahi ki takeed farmayi.",
      "Ummat ke liye bunyadi paigham yahi hai ke Quran-o-Sunnat ko mazbooti se thaama jaye, ittehad aur akhlaq ko apnaya jaye, aur ilm-o-amal ko aage barhaya jaye."
    }
  }
}

local function openSeerahSection()
  showOverlayDialog("Seerah-un-Nabi ﷺ (22 Topics)", function(body, c)
    local titles = {}
    for _, tp in ipairs(SEERAH_TOPICS) do
      table.insert(titles, tp.title)
    end

    local lastIdx = prefs.getInt("seerah_last_idx", 0)
    if lastIdx >= 1 and lastIdx <= #SEERAH_TOPICS then
      local btnRes = createStyledButton("Resume: " .. SEERAH_TOPICS[lastIdx].title, c.accent, c.btnText)
      btnRes.setOnClickListener(View.OnClickListener{
        onClick = function()
          local tp = SEERAH_TOPICS[lastIdx]
          openParagraphStoryReader("Seerah-un-Nabi ﷺ", tp.title, tp.paras, "Seerah", "seerah_" .. tostring(lastIdx))
        end
      })
      body.addView(btnRes)
    end

    local lblSel = TextView(ctx)
    lblSel.setText("\nSelect Topic (1 - 22):")
    lblSel.setTextColor(c.text)
    body.addView(lblSel)

    local sp = Spinner(ctx)
    sp.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, titles))
    if lastIdx >= 1 and lastIdx <= #SEERAH_TOPICS then
      sp.setSelection(lastIdx - 1)
    end
    body.addView(sp)

    local btnOpen = createStyledButton("Open Topic (Paragraph by Paragraph)", c.accent, c.btnText)
    btnOpen.setOnClickListener(View.OnClickListener{
      onClick = function()
        local idx = sp.getSelectedItemPosition() + 1
        local tp = SEERAH_TOPICS[idx]
        if tp then
          pcall(function() editor.putInt("seerah_last_idx", idx).apply() end)
          openParagraphStoryReader("Seerah-un-Nabi ﷺ", tp.title, tp.paras, "Seerah", "seerah_" .. tostring(idx))
        end
      end
    })
    body.addView(btnOpen)

    for idx, tp in ipairs(SEERAH_TOPICS) do
      local card = createCardContainer(c)
      local tvT = TextView(ctx)
      tvT.setText(tp.title .. " (" .. tostring(#tp.paras) .. " Paragraphs)")
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local btnRead = createStyledButton("Read Paragraph by Paragraph", c.bg, c.text)
      btnRead.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("seerah_last_idx", idx).apply() end)
          openParagraphStoryReader("Seerah-un-Nabi ﷺ", tp.title, tp.paras, "Seerah", "seerah_" .. tostring(idx))
        end
      })
      card.addView(btnRead)
      body.addView(card)
    end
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

local function openTafseerDialog(surahNum, ayahNum, surahName)
  local verseKey = tostring(surahNum) .. ":" .. tostring(ayahNum)
  showOverlayDialog("Tafseer - " .. surahName .. " (" .. verseKey .. ")", function(body, c)
    local statusTv = TextView(ctx)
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

local fetchSurahAndOpen

local function openQuranReader(titleLabel, ayahsList, startIndex, resumeMeta)
  if not ayahsList or #ayahsList == 0 then
    showToast("No verses available to display")
    return
  end
  local currentIndex = startIndex or 1
  if currentIndex < 1 then currentIndex = 1 end
  if currentIndex > #ayahsList then currentIndex = #ayahsList end
  local showingTranslation = false

  showOverlayDialog(titleLabel, function(body, c, dlg)
    local audioCard = createCardContainer(c)
    local audioStatus = TextView(ctx)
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
    local tvMeta = TextView(ctx)
    tvMeta.setTextSize(15)
    tvMeta.setTextColor(c.accent)
    tvMeta.setTypeface(nil, Typeface.BOLD)
    card.addView(tvMeta)

    local tvContent = TextView(ctx)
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
    local btnCopy = createStyledButton("Copy Ayah (Arabic & Urdu)", c.card, c.text)
    local btnShareWa = createStyledButton("Share on WhatsApp", c.card, c.text)
    local btnBookmark = createStyledButton("Save to Bookmarks", c.card, c.text)

    body.addView(btnPrev)
    body.addView(btnNext)
    body.addView(btnCopy)
    body.addView(btnShareWa)
    body.addView(btnBookmark)

    if resumeMeta and resumeMeta.kind == "surah" then
      local sId = resumeMeta.id
      if sId < 114 then
        local btnNextSurah = createStyledButton("Next Surah (" .. (SURAH_NAMES[sId + 1] or "") .. ")", c.accent, c.btnText)
        btnNextSurah.setOnClickListener(View.OnClickListener{
          onClick = function()
            stopAllAudio()
            safeDismissDialog(dlg)
            fetchSurahAndOpen(sId + 1, 1, false)
          end
        })
        body.addView(btnNextSurah)
      end
      if sId > 1 then
        local btnPrevSurah = createStyledButton("Previous Surah (" .. (SURAH_NAMES[sId - 1] or "") .. ")", c.card, c.text)
        btnPrevSurah.setOnClickListener(View.OnClickListener{
          onClick = function()
            stopAllAudio()
            safeDismissDialog(dlg)
            fetchSurahAndOpen(sId - 1, 1, false)
          end
        })
        body.addView(btnPrevSurah)
      end
    end

    local function updateView()
      local item = ayahsList[currentIndex]
      if not item then return end
      btnJump.setText("Go to Ayat (" .. currentIndex .. "/" .. #ayahsList .. ")")
      if item.isBismillah then
        tvMeta.setText(item.surahName .. " | Bismillah")
        btnTafseer.setVisibility(View.GONE)
      else
        tvMeta.setText(item.surahName .. " | Ayah " .. tostring(item.numberInSurah) .. " (Global #" .. tostring(item.number) .. ")")
        if savedPlaybackMode == "ar_ur_tafseer" then
          btnTafseer.setVisibility(View.VISIBLE)
        else
          btnTafseer.setVisibility(View.GONE)
        end
      end

      if showingTranslation then
        tvContent.setText(item.urdu)
        btnSwipeLang.setText("Switch to Arabic Text")
      else
        tvContent.setText(item.arabic)
        btnSwipeLang.setText("Switch to Urdu Translation")
      end

      local labelSuffix = item.isBismillah and "Bismillah" or ("Ayah " .. tostring(item.numberInSurah))
      pcall(function()
        if resumeMeta and resumeMeta.kind == "juz" then
          editor.putString("quran_resume_kind", "juz")
            .putInt("quran_resume_id", resumeMeta.id)
            .putInt("quran_resume_index", currentIndex)
            .putString("quran_resume_label", "Para " .. tostring(resumeMeta.id) .. " - " .. item.surahName .. " (" .. labelSuffix .. ")")
            .apply()
        else
          editor.putString("quran_resume_kind", "surah")
            .putInt("quran_resume_id", item.surahNum)
            .putInt("quran_resume_index", currentIndex)
            .putString("quran_resume_label", item.surahName .. " - " .. labelSuffix)
            .apply()
        end
      end)
    end

    local playCurrentAyah
    playCurrentAyah = function()
      local item = ayahsList[currentIndex]
      if not item then return end
      showingTranslation = false
      updateView()
      audioStatus.setText(item.isBismillah and "Playing Bismillah Tilawat..." or "Playing Arabic Tilawat...")
      local arUrl = "https://cdn.islamic.network/quran/audio/128/" .. savedQari .. "/" .. tostring(item.number) .. ".mp3"
      local session = audioSessionToken

      local function afterAyahDone()
        if session ~= audioSessionToken then return end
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

      if savedPlaybackMode == "ar" then
        playAudioUrl(arUrl, afterAyahDone, function()
          if session == audioSessionToken then audioStatus.setText("Audio stream error") end
        end)
        return
      end

      playAudioUrl(arUrl, function()
        if session ~= audioSessionToken then return end
        showingTranslation = true
        updateView()
        if savedUrduAudioMode == "tts" or savedTranslator ~= "ur.jalandhry" then
          audioStatus.setText("Speaking Selected Urdu Translation (TTS)...")
          speakUrduTTS(item.urdu, afterAyahDone)
        else
          audioStatus.setText("Playing Urdu Translation (Human Voice)...")
          local urUrl = "https://cdn.islamic.network/quran/audio/64/ur.khan/" .. tostring(item.number) .. ".mp3"
          playAudioUrl(urUrl, afterAyahDone, function()
            if session == audioSessionToken then
              speakUrduTTS(item.urdu, afterAyahDone)
            end
          end)
        end
      end, function()
        if session == audioSessionToken then audioStatus.setText("Audio stream error") end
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
        if item and not item.isBismillah then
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
        local input = EditText(ctx)
        input.setHint("Enter item number (1 - " .. #ayahsList .. ")")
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
        pcall(function() jDlg.show() end)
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
          local header = item.isBismillah and (item.surahName .. " (Bismillah)") or (item.surahName .. " (" .. item.numberInSurah .. ")")
          copyToClipboard(header .. "\n\n" .. tostring(item.arabic or "") .. "\n\n" .. tostring(item.urdu or ""))
        end
      end
    })

    btnShareWa.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          local header = item.isBismillah and (item.surahName .. " (Bismillah)") or (item.surahName .. " (" .. item.numberInSurah .. ")")
          shareOnWhatsApp(header .. "\n\n" .. tostring(item.arabic or "") .. "\n\n" .. tostring(item.urdu or "") .. "\n\nShared via Islamic Hub Pro")
        end
      end
    })

    btnBookmark.setOnClickListener(View.OnClickListener{
      onClick = function()
        local item = ayahsList[currentIndex]
        if item then
          local header = item.isBismillah and (item.surahName .. " - Bismillah") or (item.surahName .. " - Ayah " .. item.numberInSurah)
          saveBookmark(header, tostring(item.arabic or "") .. "\n\n" .. tostring(item.urdu or ""), "Quran")
        end
      end
    })

    updateView()
  end)
end

local function makeBismillahItem(surahNum, surahName)
  return {
    number = 1,
    numberInSurah = 0,
    surahNum = surahNum,
    surahName = surahName,
    arabic = "بِسْمِ اللّٰهِ الرَّحْمٰنِ الرَّحِيْمِ",
    urdu = "شروع اللہ کے نام سے جو بڑا مہربان نہایت رحم والا ہے۔",
    isBismillah = true
  }
end

fetchSurahAndOpen = function(surahNum, startAyah, isRawIndex)
  showToast("Loading Surah...")
  local url = "https://api.alquran.cloud/v1/surah/" .. tostring(surahNum) .. "/editions/quran-uthmani," .. savedTranslator
  httpGet(url, function(res, err)
    if not res then
      showRetryDialog("Surah Load Error", "Network error while loading Surah: " .. tostring(err), function()
        fetchSurahAndOpen(surahNum, startAyah, isRawIndex)
      end)
      return
    end
    local ok, json = pcall(function() return JSONObject(res) end)
    if not ok or not json or not json.has("data") then
      showRetryDialog("Surah Load Error", "Failed to parse Surah data.", function()
        fetchSurahAndOpen(surahNum, startAyah, isRawIndex)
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

    local hasAddedBismillah = false
    if surahNum ~= 1 and surahNum ~= 9 then
      table.insert(list, makeBismillahItem(surahNum, sName))
      hasAddedBismillah = true
    end

    for i = 0, arAyahs.length() - 1 do
      local a = arAyahs.getJSONObject(i)
      local u = urAyahs.getJSONObject(i)
      table.insert(list, {
        number = a.optInt("number", 1),
        numberInSurah = a.optInt("numberInSurah", i + 1),
        surahNum = surahNum,
        surahName = sName,
        arabic = a.optString("text", ""),
        urdu = u.optString("text", ""),
        isBismillah = false
      })
    end

    local openIdx = startAyah or 1
    if not isRawIndex and hasAddedBismillah and startAyah and startAyah > 1 then
      openIdx = startAyah + 1
    end
    openQuranReader(sName, list, openIdx, {kind = "surah", id = surahNum})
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
        local sNum = sObj.optInt("number", 1)
        local aInSurah = a.optInt("numberInSurah", 1)
        local sName = SURAH_NAMES[sNum] or sObj.optString("englishName", "Surah")

        if aInSurah == 1 and sNum ~= 1 and sNum ~= 9 then
          table.insert(list, makeBismillahItem(sNum, sName))
        end

        table.insert(list, {
          number = a.optInt("number", 1),
          numberInSurah = aInSurah,
          surahNum = sNum,
          surahName = sName,
          arabic = a.optString("text", ""),
          urdu = u.optString("text", ""),
          isBismillah = false
        })
      end
      openQuranReader("Para / Juz " .. tostring(juzNum), list, startIndex or 1, {kind = "juz", id = juzNum})
    end)
  end)
end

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
            fetchSurahAndOpen(resumeId, resumeIdx, true)
          end
        end
      })
      body.addView(btnResume)
    end

    local lblQuick = TextView(ctx)
    lblQuick.setText("\nQuick Surahs (Daily Recitation):")
    lblQuick.setTextColor(c.text)
    body.addView(lblQuick)

    local quickSurahIds = {18, 36, 55, 56, 67, 73}
    local quickSurahNames = {
      "18. Surah Al-Kahf", "36. Surah Ya-Sin", "55. Surah Ar-Rahman",
      "56. Surah Al-Waqi'ah", "67. Surah Al-Mulk", "73. Surah Al-Muzzammil"
    }
    local spQuick = Spinner(ctx)
    spQuick.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, quickSurahNames))
    body.addView(spQuick)

    local btnOpenQuick = createStyledButton("Open Quick Surah", c.accent, c.btnText)
    btnOpenQuick.setOnClickListener(View.OnClickListener{
      onClick = function()
        local chosenId = quickSurahIds[spQuick.getSelectedItemPosition() + 1] or 67
        fetchSurahAndOpen(chosenId, 1, false)
      end
    })
    body.addView(btnOpenQuick)

    local lblQari = TextView(ctx)
    lblQari.setText("\nSelect Qari (Reciter):")
    lblQari.setTextColor(c.text)
    body.addView(lblQari)

    local qariIds = {"ar.alafasy", "ar.abdulbasitmurattal", "ar.abdulsamad", "ar.husary", "ar.minshawi", "ar.saoodshuraym", "ar.mahermuaiqly", "ar.ahmedajamy"}
    local qariNames = {"Mishary Rashid Alafasy", "Abdul Basit (Murattal)", "Abdul Basit (Mujawwad)", "Mahmoud Khalil Al-Husary", "Mohamed Siddiq Al-Minshawi", "Saud Al-Shuraim", "Maher Al-Muaiqly", "Ahmed Al-Ajmy"}
    local spQari = Spinner(ctx)
    spQari.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, qariNames))
    local qariInitDone = false
    for i, id in ipairs(qariIds) do
      if id == savedQari then spQari.setSelection(i - 1) end
    end
    spQari.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
      onItemSelected = function(parent, view, pos, id)
        if not qariInitDone then
          qariInitDone = true
          return
        end
        savedQari = qariIds[pos + 1] or "ar.alafasy"
        pcall(function() editor.putString("qari", savedQari).apply() end)
      end,
      onNothingSelected = function() end
    })
    body.addView(spQari)

    local lblSurah = TextView(ctx)
    lblSurah.setText("\nSelect Surah (1 - 114):")
    lblSurah.setTextColor(c.text)
    body.addView(lblSurah)

    local spSurah = Spinner(ctx)
    spSurah.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, SURAH_NAMES))
    body.addView(spSurah)

    local btnOpenSurah = createStyledButton("Open Selected Surah", c.accent, c.btnText)
    btnOpenSurah.setOnClickListener(View.OnClickListener{
      onClick = function()
        fetchSurahAndOpen(spSurah.getSelectedItemPosition() + 1, 1, false)
      end
    })
    body.addView(btnOpenSurah)

    local lblPara = TextView(ctx)
    lblPara.setText("\nSelect Para (Juz 1 - 30):")
    lblPara.setTextColor(c.text)
    body.addView(lblPara)

    local paraList = {}
    for i = 1, 30 do table.insert(paraList, "Para / Juz " .. tostring(i)) end
    local spPara = Spinner(ctx)
    spPara.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, paraList))
    body.addView(spPara)

    local btnOpenPara = createStyledButton("Open Selected Para", c.card, c.text)
    btnOpenPara.setOnClickListener(View.OnClickListener{
      onClick = function()
        fetchJuzAndOpen(spPara.getSelectedItemPosition() + 1, 1)
      end
    })
    body.addView(btnOpenPara)

    local lblSearch = TextView(ctx)
    lblSearch.setText("\nSearch in Quran (English / Arabic):")
    lblSearch.setTextColor(c.text)
    body.addView(lblSearch)

    local etSearch = EditText(ctx)
    etSearch.setHint("e.g. patience, mercy, Allah")
    body.addView(etSearch)

    local btnSearch = createStyledButton("Search Quran", c.accent, c.btnText)
    btnSearch.setOnClickListener(View.OnClickListener{
      onClick = function()
        local kw = trimStr(etSearch.getText().toString())
        if kw == "" then
          showToast("Please enter a keyword")
          return
        end
        showToast("Searching Quran...")
        local encoded = urlEncodeParam(kw)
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
              pcall(function()
                local m = matches.getJSONObject(i)
                local sObj = m.getJSONObject("surah")
                local sNum = sObj.optInt("number", 1)
                local aNum = m.optInt("numberInSurah", 1)
                local card = createCardContainer(sc)
                local tv = TextView(ctx)
                tv.setText((SURAH_NAMES[sNum] or sObj.optString("englishName", "Surah")) .. " - Ayah " .. aNum .. "\n\n" .. m.optString("text", ""))
                tv.setTextColor(sc.text)
                tv.setTextSize(16)
                card.addView(tv)

                local btnGo = createStyledButton("Open Surah at Ayah " .. aNum, sc.accent, sc.btnText)
                btnGo.setOnClickListener(View.OnClickListener{
                  onClick = function() fetchSurahAndOpen(sNum, aNum, false) end
                })
                card.addView(btnGo)
                sBody.addView(card)
              end)
            end
          end)
        end)
      end
    })
    body.addView(btnSearch)
  end)
end

local function openHadithSection()
  local books = {
    {name = "Sahih al-Bukhari", urSlug = "urd-bukhari", arSlug = "ara-bukhari", count = 7563},
    {name = "Sahih Muslim", urSlug = "urd-muslim", arSlug = "ara-muslim", count = 7563},
    {name = "Jami at-Tirmidhi", urSlug = "urd-tirmidhi", arSlug = "ara-tirmidhi", count = 3956},
    {name = "Sunan Abi Dawud", urSlug = "urd-abudawud", arSlug = "ara-abudawud", count = 5274},
    {name = "Sunan an-Nasa'i", urSlug = "urd-nasai", arSlug = "ara-nasai", count = 5758},
    {name = "Sunan Ibn Majah", urSlug = "urd-ibnmajah", arSlug = "ara-ibnmajah", count = 4341}
  }

  local function loadHadithViewer(bookIdx, hNum)
    local b = books[bookIdx]
    if not b then return end
    showOverlayDialog(b.name .. " - Hadith #" .. tostring(hNum), function(hBody, hc)
      local tvArabic = TextView(ctx)
      tvArabic.setText("Loading Arabic & Urdu Hadith...")
      tvArabic.setTextSize(savedFontSize + 1)
      tvArabic.setTextColor(hc.text)
      hBody.addView(tvArabic)

      local tvUrdu = TextView(ctx)
      tvUrdu.setText("")
      tvUrdu.setTextSize(savedFontSize)
      tvUrdu.setTextColor(hc.text)
      tvUrdu.setPadding(0, 14, 0, 14)
      hBody.addView(tvUrdu)

      local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", hc.accent, hc.btnText)
      btnRetry.setVisibility(View.GONE)
      hBody.addView(btnRetry)

      local btnNextAvail = createStyledButton("Try Next Hadith Number", hc.card, hc.text)
      btnNextAvail.setVisibility(View.GONE)
      hBody.addView(btnNextAvail)

      local currentH = hNum
      local currentArabicText = ""
      local currentUrduText = ""

      local function extractHadithText(rawJson)
        if not rawJson or trimStr(rawJson) == "" then return "" end
        local ok, json = pcall(function() return JSONObject(rawJson) end)
        if ok and json then
          if json.has("hadiths") then
            local arr = json.optJSONArray("hadiths")
            if arr and arr.length() > 0 then
              local obj0 = arr.optJSONObject(0)
              if obj0 then
                return trimStr(obj0.optString("text", ""))
              end
            end
          end
          if json.has("text") then
            return trimStr(json.optString("text", ""))
          end
        end
        return ""
      end

      local function fetchSingle(num)
        btnRetry.setVisibility(View.GONE)
        btnNextAvail.setVisibility(View.GONE)
        tvArabic.setText("Loading Hadith #" .. tostring(num) .. "...")
        tvUrdu.setText("")
        currentArabicText = ""
        currentUrduText = ""

        local urUrl = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. b.urSlug .. "/" .. tostring(num) .. ".json"
        local arUrl = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. b.arSlug .. "/" .. tostring(num) .. ".json"

        httpGet(urUrl, function(urRes, err)
          currentUrduText = extractHadithText(urRes)
          httpGet(arUrl, function(arRes)
            currentArabicText = extractHadithText(arRes)

            if currentArabicText == "" and currentUrduText == "" then
              tvArabic.setText("Hadith #" .. tostring(num) .. " is not available in this edition.")
              tvUrdu.setText(err and ("Details: " .. tostring(err)) or "You can try the next Hadith number.")
              btnRetry.setVisibility(View.VISIBLE)
              if currentH < b.count then
                btnNextAvail.setVisibility(View.VISIBLE)
              end
              return
            end

            if currentArabicText ~= "" then
              tvArabic.setText(b.name .. " | Hadith #" .. tostring(num) .. "\n\n" .. currentArabicText)
            else
              tvArabic.setText(b.name .. " | Hadith #" .. tostring(num))
            end

            if currentUrduText ~= "" then
              tvUrdu.setText("Urdu Translation:\n" .. currentUrduText)
            else
              tvUrdu.setText("Urdu Translation: Is number ka Urdu tarjuma is edition mein dastiyab nahi hai.")
              if currentH < b.count then
                btnNextAvail.setVisibility(View.VISIBLE)
              end
            end

            pcall(function()
              editor.putInt("hadith_resume_book", bookIdx)
                .putInt("hadith_resume_num", num)
                .putString("hadith_resume_label", b.name .. " - Hadith #" .. tostring(num))
                .apply()
            end)
          end)
        end)
      end

      btnRetry.setOnClickListener(View.OnClickListener{
        onClick = function() fetchSingle(currentH) end
      })

      btnNextAvail.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentH < b.count then
            stopAllAudio()
            currentH = currentH + 1
            fetchSingle(currentH)
          end
        end
      })

      local btnListen = createStyledButton("Listen Hadith (Arabic & Urdu)", hc.accent, hc.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentArabicText ~= "" or currentUrduText ~= "" then
            speakArabicThenUrdu(currentArabicText, currentUrduText, nil)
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
          else
            showToast("First Hadith")
          end
        end
      })

      btnN.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentH < b.count then
            stopAllAudio()
            currentH = currentH + 1
            fetchSingle(currentH)
          else
            showToast("End of book range")
          end
        end
      })

      local btnCopyH = createStyledButton("Copy Hadith", hc.card, hc.text)
      btnCopyH.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentUrduText ~= "" or currentArabicText ~= "" then
            local fullText = b.name .. " - Hadith #" .. tostring(currentH)
            if currentArabicText ~= "" then fullText = fullText .. "\n\n" .. currentArabicText end
            if currentUrduText ~= "" then fullText = fullText .. "\n\n" .. currentUrduText end
            copyToClipboard(fullText)
          end
        end
      })
      hBody.addView(btnCopyH)

      local btnShareWaH = createStyledButton("Share on WhatsApp", hc.card, hc.text)
      btnShareWaH.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentUrduText ~= "" or currentArabicText ~= "" then
            local fullText = b.name .. " - Hadith #" .. tostring(currentH)
            if currentArabicText ~= "" then fullText = fullText .. "\n\n" .. currentArabicText end
            if currentUrduText ~= "" then fullText = fullText .. "\n\n" .. currentUrduText end
            shareOnWhatsApp(fullText .. "\n\nShared via Islamic Hub Pro")
          end
        end
      })
      hBody.addView(btnShareWaH)

      local btnBm = createStyledButton("Bookmark Hadith", hc.card, hc.text)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function()
          if currentUrduText ~= "" or currentArabicText ~= "" then
            local fullText = ""
            if currentArabicText ~= "" then fullText = currentArabicText .. "\n\n" end
            if currentUrduText ~= "" then fullText = fullText .. currentUrduText end
            saveBookmark(b.name .. " #" .. tostring(currentH), fullText, "Hadith")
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
        onClick = function() loadHadithViewer(hResumeBook, hResumeNum) end
      })
      body.addView(btnResumeH)
    end

    local bookNames = {}
    for _, b in ipairs(books) do table.insert(bookNames, b.name .. " (~" .. tostring(b.count) .. ")") end

    local lblB = TextView(ctx)
    lblB.setText("\nSelect Hadith Book:")
    lblB.setTextColor(c.text)
    body.addView(lblB)

    local spBook = Spinner(ctx)
    spBook.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, bookNames))
    body.addView(spBook)

    local etNum = EditText(ctx)
    etNum.setHint("Enter Hadith Number (e.g. 1)")
    etNum.setInputType(2)
    body.addView(etNum)

    local btnRead = createStyledButton("Read Hadith by Number", c.accent, c.btnText)
    btnRead.setOnClickListener(View.OnClickListener{
      onClick = function()
        local num = tonumber(etNum.getText().toString()) or 1
        if num < 1 then num = 1 end
        loadHadithViewer(spBook.getSelectedItemPosition() + 1, math.floor(num))
      end
    })
    body.addView(btnRead)

    local lblSearchH = TextView(ctx)
    lblSearchH.setText("\nSearch Hadith by Keyword (Urdu / Arabic):")
    lblSearchH.setTextColor(c.text)
    body.addView(lblSearchH)

    local etSearchH = EditText(ctx)
    etSearchH.setHint("e.g. نماز, روزہ, والدین, صبر")
    body.addView(etSearchH)

    local runHadithSearch
    runHadithSearch = function()
      local kw = trimStr(etSearchH.getText().toString())
      if kw == "" then
        showToast("Please enter a search word")
        return
      end
      local bIdx = spBook.getSelectedItemPosition() + 1
      local b = books[bIdx]
      showToast("Searching " .. b.name .. "...")

      local function searchInSlug(slug, isFallback)
        local url = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. slug .. ".min.json"
        httpGet(url, function(res, err)
          if not res then
            showRetryDialog("Hadith Search Error", "Unable to search " .. b.name .. ": " .. tostring(err), function()
              runHadithSearch()
            end)
            return
          end
          local ok, obj = pcall(function() return JSONObject(res) end)
          if not ok or not obj or not obj.has("hadiths") then
            showToast("Unable to parse book data")
            return
          end
          local arr = obj.optJSONArray("hadiths")
          local found = {}
          if arr then
            for i = 0, arr.length() - 1 do
              pcall(function()
                local hObj = arr.optJSONObject(i)
                if hObj then
                  local txt = trimStr(hObj.optString("text", ""))
                  if txt ~= "" and txt:find(kw, 1, true) then
                    local hNo = hObj.optInt("hadithnumber", 0)
                    if hNo <= 0 then hNo = i + 1 end
                    table.insert(found, {num = hNo, text = txt})
                  end
                end
              end)
              if #found >= 25 then break end
            end
          end

          if #found == 0 then
            if not isFallback then
              searchInSlug(b.arSlug, true)
            else
              showToast("No matching Hadiths found")
            end
            return
          end

          showOverlayDialog("Search Results (" .. #found .. "): " .. kw, function(sBody, sc)
            for _, item in ipairs(found) do
              local card = createCardContainer(sc)
              local tv = TextView(ctx)
              tv.setText(b.name .. " - Hadith #" .. tostring(item.num) .. "\n\n" .. item.text)
              tv.setTextColor(sc.text)
              tv.setTextSize(16)
              card.addView(tv)

              local btnOpen = createStyledButton("Open Hadith #" .. tostring(item.num) .. " (Arabic & Urdu)", sc.accent, sc.btnText)
              btnOpen.setOnClickListener(View.OnClickListener{
                onClick = function() loadHadithViewer(bIdx, item.num) end
              })
              card.addView(btnOpen)
              sBody.addView(card)
            end
          end)
        end)
      end

      searchInSlug(b.urSlug, false)
    end

    local btnSearchH = createStyledButton("Search in Selected Book", c.card, c.text)
    btnSearchH.setOnClickListener(View.OnClickListener{
      onClick = function() runHadithSearch() end
    })
    body.addView(btnSearchH)
  end)
end

local function openKalimasAndNamaz()
  local kalimas = {
    {title = "1st Kalima (Tayyab)", ar = "لَا إِلٰهَ إِلَّا اللهُ مُحَمَّدٌ رَّسُولُ اللهِ", ur = "اللہ کے سوا کوئی معبود نہیں، حضرت محمد صلی اللہ علیہ وسلم اللہ کے رسول ہیں۔"},
    {title = "2nd Kalima (Shahadat)", ar = "أَشْهَدُ أَنْ لَّا إِلٰهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ وَأَنَّ مُحَمَّدًا عَبْدُهُ وَرَسُولُهُ", ur = "میں گواہی دیتا ہوں کہ اللہ کے سوا کوئی معبود نہیں، وہ اکیلا ہے اس کا کوئی شریک نہیں، اور میں گواہی دیتا ہوں کہ حضرت محمد صلی اللہ علیہ وسلم اللہ کے بندے اور رسول ہیں۔"},
    {title = "3rd Kalima (Tamjeed)", ar = "سُبْحَانَ اللهِ وَالْحَمْدُ لِلّٰهِ وَلَا إِلٰهَ إِلَّا اللهُ وَاللهُ أَكْبَرُ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ الْعَلِيِّ الْعَظِيمِ", ur = "اللہ پاک ہے اور تمام تعریفیں اللہ کے لیے ہیں، اور اللہ کے سوا کوئی معبود نہیں، اور اللہ سب سے بڑا ہے، اور گناہوں سے بچنے کی طاقت اور نیکی کرنے کی قوت صرف اللہ ہی کی طرف سے ہے جو بہت بلند اور عظمت والا ہے۔"},
    {title = "4th Kalima (Tauheed)", ar = "لَا إِلٰهَ إِلَّا اللهُ وَحْدَهُ لَا شَرِيكَ لَهُ لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ يُحْيِي وَيُمِيتُ وَهُوَ حَيٌّ لَّا يَمُوتُ أَبَدًا أَبَدًا ذُو الْجَلَالِ وَالْإِكْرَامِ بِيَدِهِ الْخَيْرُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ", ur = "اللہ کے سوا کوئی معبود نہیں، وہ اکیلا ہے اس کا کوئی شریک نہیں، اسی کی بادشاہی ہے اور اسی کے لیے تمام تعریفیں ہیں، وہی زندہ کرتا ہے اور مارتا ہے، اور وہ ہمیشہ زندہ رہنے والا ہے جسے کبھی موت نہیں آئے گی، بڑی شان اور بزرگی والا ہے، اسی کے ہاتھ میں بھلائی ہے اور وہ ہر چیز پر قادر ہے۔"},
    {title = "5th Kalima (Astaghfar)", ar = "أَسْتَغْفِرُ اللهَ رَبِّي مِنْ كُلِّ ذَنْبٍ أَذْنَبْتُهُ عَمَدًا أَوْ خَطَأً سِرًّا أَوْ عَلَانِيَةً وَأَتُوبُ إِلَيْهِ مِنَ الذَّنْبِ الَّذِي أَعْلَمُ وَمِنَ الذَّنْبِ الَّذِي لَا أَعْلَمُ إِنَّكَ أَنْتَ عَلَّامُ الْغُيُوبِ وَسَتَّارُ الْعُيُوبِ وَغَفَّارُ الذُّنُوبِ وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللهِ الْعَلِيِّ الْعَظِيمِ", ur = "میں اپنے پروردگار اللہ سے ہر اس گناہ کی معافی مانگتا ہوں جو میں نے جان بوجھ کر یا بھول چوک سے، چھپ کر یا کھلم کھلا کیا، اور میں اس کے حضور توبہ کرتا ہوں اس گناہ سے بھی جسے میں جانتا ہوں اور اس گناہ سے بھی جسے میں نہیں جانتا۔ بے شک تو غیبوں کا جاننے والا، عیبوں کا چھپانے والا اور گناہوں کا بخشنے والا ہے۔"},
    {title = "6th Kalima (Radd-e-Kufr)", ar = "اللّٰهُمَّ إِنِّي أَعُوذُ بِكَ مِنْ أَنْ أُشْرِكَ بِكَ شَيْئًا وَأَنَا أَعْلَمُ بِهِ وَأَسْتَغْفِرُكَ لِمَا لَا أَعْلَمُ بِهِ تُبْتُ عَنْهُ وَتَبَرَّأْتُ مِنَ الْكُفْرِ وَالشِّرْكِ وَالْكِذْبِ وَالْغِيبَةِ وَالْبِدْعَةِ وَالنَّمِيمَةِ وَالْفَوَاحِشِ وَالْبُهْتَانِ وَالْمَعَاصِي كُلِّهَا وَأَسْلَمْتُ وَأَقُولُ لَا إِلٰهَ إِلَّا اللهُ مُحَمَّدٌ رَّسُولُ اللهِ", ur = "اے اللہ میں تیری پناہ مانگتا ہوں اس بات سے کہ میں جان بوجھ کر کسی چیز کو تیرا شریک ٹھہراؤں، اور تجھ سے بخشش مانگتا ہوں اس شرک سے جسے میں نہیں جانتا، میں نے اس سے توبہ کی اور بیزار ہوا کفر، شرک، جھوٹ، غیبت، بدعت، چغلی، بے حیائی، بہتان اور تمام گناہوں سے، اور میں اسلام لایا اور کہتا ہوں کہ اللہ کے سوا کوئی معبود نہیں، حضرت محمد صلی اللہ علیہ وسلم اللہ کے رسول ہیں۔"},
    {title = "Wuzu & Essential Namaz Guide", ar = "فرائضِ وضو (4): 1۔ پورا چہرہ دھونا 2۔ کہنیوں سمیت دونوں ہاتھ دھونا 3۔ چوتھائی سر کا مسح کرنا 4۔ ٹخنوں سمیت دونوں پاؤں دھونا۔", ur = "نماز کے بنیادی ارکان: تکبیرِ تحریمہ (اللہ اکبر)، قیام (ثناء، سورۃ الفاتحہ اور کوئی سورت)، رکوع (سبحان ربی العظیم)، قومہ (سمع اللہ لمن حمدہ، ربنا لک الحمد)، دو سجدے (سبحان ربی الاعلیٰ)، اور قعدہ اخیرہ (التحیات، درودِ ابراہیمی، دعائے ماثورہ اور دونوں طرف سلام پھیرنا)۔"}
  }

  local function openSingleKalima(idx)
    local k = kalimas[idx]
    if not k then return end
    pcall(function() editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply() end)
    showOverlayDialog(k.title, function(body, c)
      local card = createCardContainer(c)
      local tvB = TextView(ctx)
      tvB.setText(tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or ""))
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize + 1)
      card.addView(tvB)
      body.addView(card)

      local btnListen = createStyledButton("Listen (Arabic & Urdu)", c.accent, c.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function() speakArabicThenUrdu(k.ar, k.ur, nil) end
      })
      body.addView(btnListen)

      local btnStop = createStyledButton("Stop Voice", c.card, c.text)
      btnStop.setOnClickListener(View.OnClickListener{
        onClick = function() stopAllAudio() end
      })
      body.addView(btnStop)

      local btnCopy = createStyledButton("Copy", c.card, c.text)
      btnCopy.setOnClickListener(View.OnClickListener{
        onClick = function() copyToClipboard(k.title .. "\n\n" .. tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or "")) end
      })
      body.addView(btnCopy)

      local btnShare = createStyledButton("Share on WhatsApp", c.card, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function() shareOnWhatsApp(k.title .. "\n\n" .. tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or "") .. "\n\nShared via Islamic Hub Pro") end
      })
      body.addView(btnShare)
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
      local tvT = TextView(ctx)
      tvT.setText(k.title)
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvB = TextView(ctx)
      tvB.setText("\n" .. tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or ""))
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize)
      card.addView(tvB)

      local btnListen = createStyledButton("Listen (Arabic & Urdu)", c.accent, c.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply() end)
          speakArabicThenUrdu(k.ar, k.ur, nil)
        end
      })
      card.addView(btnListen)

      local btnOpenFocus = createStyledButton("Open & Mark Last Read", c.bg, c.text)
      btnOpenFocus.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleKalima(idx) end
      })
      card.addView(btnOpenFocus)

      local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply() end)
          shareOnWhatsApp(k.title .. "\n\n" .. tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or "") .. "\n\nShared via Islamic Hub Pro")
        end
      })
      card.addView(btnShare)

      local btnCopy = createStyledButton("Copy", c.bg, c.text)
      btnCopy.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("kalima_resume_idx", idx).putString("kalima_resume_label", k.title).apply() end)
          copyToClipboard(k.title .. "\n\n" .. tostring(k.ar or "") .. "\n\n" .. tostring(k.ur or ""))
        end
      })
      card.addView(btnCopy)
      body.addView(card)
    end
  end)
end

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
    pcall(function() editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply() end)
    showOverlayDialog(d.title, function(body, c)
      local card = createCardContainer(c)
      local tvB = TextView(ctx)
      tvB.setText(tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or ""))
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize + 1)
      card.addView(tvB)
      body.addView(card)

      local btnListen = createStyledButton("Listen (Arabic & Urdu)", c.accent, c.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function() speakArabicThenUrdu(d.ar, d.ur, nil) end
      })
      body.addView(btnListen)

      local btnStop = createStyledButton("Stop Voice", c.card, c.text)
      btnStop.setOnClickListener(View.OnClickListener{
        onClick = function() stopAllAudio() end
      })
      body.addView(btnStop)

      local btnShare = createStyledButton("Share on WhatsApp", c.card, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function() shareOnWhatsApp(d.title .. "\n\n" .. tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or "") .. "\n\nShared via Islamic Hub Pro") end
      })
      body.addView(btnShare)

      local btnBm = createStyledButton("Bookmark Dua", c.card, c.text)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function() saveBookmark(d.title, tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or ""), "Dua") end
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
      local tvT = TextView(ctx)
      tvT.setText(d.title)
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvB = TextView(ctx)
      tvB.setText("\n" .. tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or ""))
      tvB.setTextColor(c.text)
      tvB.setTextSize(savedFontSize)
      card.addView(tvB)

      local btnListen = createStyledButton("Listen (Arabic & Urdu)", c.accent, c.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply() end)
          speakArabicThenUrdu(d.ar, d.ur, nil)
        end
      })
      card.addView(btnListen)

      local btnOpenDua = createStyledButton("Open & Mark Last Read", c.bg, c.text)
      btnOpenDua.setOnClickListener(View.OnClickListener{
        onClick = function() openSingleDua(idx) end
      })
      card.addView(btnOpenDua)

      local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply() end)
          shareOnWhatsApp(d.title .. "\n\n" .. tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or "") .. "\n\nShared via Islamic Hub Pro")
        end
      })
      card.addView(btnShare)

      local btnBm = createStyledButton("Bookmark Dua", c.bg, c.text)
      btnBm.setOnClickListener(View.OnClickListener{
        onClick = function()
          pcall(function() editor.putInt("dua_resume_idx", idx).putString("dua_resume_label", d.title).apply() end)
          saveBookmark(d.title, tostring(d.ar or "") .. "\n\n" .. tostring(d.ur or ""), "Dua")
        end
      })
      card.addView(btnBm)
      body.addView(card)
    end
  end)
end

local function openAsmaUlHusna()
  local names = {
    {ar = "الرَّحْمٰنُ", ur = "1. نہایت مہربان"}, {ar = "الرَّحِيْمُ", ur = "2. بے حد رحم والا"}, {ar = "الْمَلِكُ", ur = "3. حقیقی بادشاہ"},
    {ar = "الْقُدُّوْسُ", ur = "4. ہر عیب سے پاک"}, {ar = "السَّلَامُ", ur = "5. سلامتی دینے والا"}, {ar = "الْمُؤْمِنُ", ur = "6. امن دینے والا"},
    {ar = "الْمُهَيْمِنُ", ur = "7. نگہبان"}, {ar = "الْعَزِيْزُ", ur = "8. سب پر غالب"}, {ar = "الْجَبَّارُ", ur = "9. زبردست"},
    {ar = "الْمُتَكَبِّرُ", ur = "10. بڑائی والا"}, {ar = "الْخَالِقُ", ur = "11. پیدا کرنے والا"}, {ar = "الْبَارِئُ", ur = "12. جان ڈالنے والا"},
    {ar = "الْمُصَوِّرُ", ur = "13. صورت بنانے والا"}, {ar = "الْغَفَّارُ", ur = "14. بہت بخشنے والا"}, {ar = "الْقَهَّارُ", ur = "15. سب کو قابو میں رکھنے والا"},
    {ar = "الْوَهَّابُ", ur = "16. سب کچھ عطا کرنے والا"}, {ar = "الرَّزَّاقُ", ur = "17. روزی دینے والا"}, {ar = "الْفَتَّاحُ", ur = "18. کھولنے والا"},
    {ar = "الْعَلِيْمُ", ur = "19. سب کچھ جاننے والا"}, {ar = "الْقَابِضُ", ur = "20. روزی تنگ کرنے والا"}, {ar = "الْبَاسِطُ", ur = "21. روزی کشادہ کرنے والا"},
    {ar = "الْخَافِضُ", ur = "22. پست کرنے والا"}, {ar = "الرَّافِعُ", ur = "23. بلند کرنے والا"}, {ar = "الْمُعِزُّ", ur = "24. عزت دینے والا"},
    {ar = "الْمُذِلُّ", ur = "25. ذلت دینے والا"}, {ar = "السَّمِيْعُ", ur = "26. سب کچھ سننے والا"}, {ar = "الْبَصِيْرُ", ur = "27. سب کچھ دیکھنے والا"},
    {ar = "الْحَكَمُ", ur = "28. فیصلہ کرنے والا"}, {ar = "الْعَدْلُ", ur = "29. انصاف کرنے والا"}, {ar = "اللَّطِيْفُ", ur = "30. باریک بین و مہربان"},
    {ar = "الْخَبِيْرُ", ur = "31. ہر بات سے باخبر"}, {ar = "الْحَلِيْمُ", ur = "32. بردبار"}, {ar = "الْعَظِيْمُ", ur = "33. بہت عظمت والا"},
    {ar = "الْغَفُوْرُ", ur = "34. بہت بخشنے والا"}, {ar = "الشَّكُوْرُ", ur = "35. قدر دان"}, {ar = "الْعَلِيُّ", ur = "36. سب سے بلند"},
    {ar = "الْكَبِيْرُ", ur = "37. سب سے بڑا"}, {ar = "الْحَفِيْظُ", ur = "38. حفاظت کرنے والا"}, {ar = "الْمُقِيْتُ", ur = "39. روزی پہنچانے والا"},
    {ar = "الْحَسِيْبُ", ur = "40. حساب لینے والا"}, {ar = "الْجَلِيْلُ", ur = "41. بلند مرتبے والا"}, {ar = "الْكَرِيْمُ", ur = "42. کرم کرنے والا"},
    {ar = "الرَّقِيْبُ", ur = "43. نگہبان"}, {ar = "الْمُجِيْبُ", ur = "44. دعائیں قبول کرنے والا"}, {ar = "الْوَاسِعُ", ur = "45. وسعت والا"},
    {ar = "الْحَكِيْمُ", ur = "46. حکمت والا"}, {ar = "الْوَدُوْدُ", ur = "47. محبت کرنے والا"}, {ar = "الْمَجِيْدُ", ur = "48. بڑی شان والا"},
    {ar = "الْبَاعِثُ", ur = "49. اٹھانے والا"}, {ar = "الشَّهِيْدُ", ur = "50. حاضر و ناظر"}, {ar = "الْحَقُّ", ur = "51. برحق"},
    {ar = "الْوَكِيْلُ", ur = "52. کارساز"}, {ar = "الْقَوِيُّ", ur = "53. طاقتور"}, {ar = "الْمَتِيْنُ", ur = "54. مضبوط"},
    {ar = "الْوَلِيُّ", ur = "55. مددگار"}, {ar = "الْحَمِيْدُ", ur = "56. تعریف کے لائق"}, {ar = "الْمُحْصِيْ", ur = "57. شمار کرنے والا"},
    {ar = "الْمُبْدِئُ", ur = "58. پہلی بار پیدا کرنے والا"}, {ar = "الْمُعِيْدُ", ur = "59. دوبارہ پیدا کرنے والا"}, {ar = "الْمُحْيِيْ", ur = "60. زندہ کرنے والا"},
    {ar = "الْمُمِيْتُ", ur = "61. موت دینے والا"}, {ar = "الْحَيُّ", ur = "62. ہمیشہ زندہ"}, {ar = "الْقَيُّوْمُ", ur = "63. سب کو قائم رکھنے والا"},
    {ar = "الْوَاجِدُ", ur = "64. پانے والا"}, {ar = "الْمَاجِدُ", ur = "65. بزرگی والا"}, {ar = "الْوَاحِدُ", ur = "66. اکیلا"},
    {ar = "الْأَحَدُ", ur = "67. یکتا"}, {ar = "الصَّمَدُ", ur = "68. بے نیاز"}, {ar = "الْقَادِرُ", ur = "69. قدرت والا"},
    {ar = "الْمُقْتَدِرُ", ur = "70. مکمل اختیار والا"}, {ar = "الْمُقَدِّمُ", ur = "71. آگے کرنے والا"}, {ar = "الْمُؤَخِّرُ", ur = "72. پیچھے کرنے والا"},
    {ar = "الْأَوَّلُ", ur = "73. سب سے پہلے"}, {ar = "الْآخِرُ", ur = "74. سب کے بعد"}, {ar = "الظَّاهِرُ", ur = "75. ظاہر"},
    {ar = "الْبَاطِنُ", ur = "76. پوشیدہ"}, {ar = "الْوَالِيْ", ur = "77. مالک و حاکم"}, {ar = "الْمُتَعَالِيْ", ur = "78. سب سے بلند و برتر"},
    {ar = "الْبَرُّ", ur = "79. احسان کرنے والا"}, {ar = "التَّوَّابُ", ur = "80. توبہ قبول کرنے والا"}, {ar = "الْمُنْتَقِمُ", ur = "81. بدلہ لینے والا"},
    {ar = "الْعَفُوُّ", ur = "82. معاف کرنے والا"}, {ar = "الرَّءُوْفُ", ur = "83. نہایت شفیق"}, {ar = "مَالِكُ الْمُلْكِ", ur = "84. بادشاہی کا مالک"},
    {ar = "ذُو الْجَلَالِ وَالْإِكْرَامِ", ur = "85. جلال اور اکرام والا"}, {ar = "الْمُقْسِطُ", ur = "86. انصاف کرنے والا"}, {ar = "الْجَامِعُ", ur = "87. جمع کرنے والا"},
    {ar = "الْغَنِيُّ", ur = "88. بے پرواہ و غنی"}, {ar = "الْمُغْنِيْ", ur = "89. غنی کرنے والا"}, {ar = "الْمَانِعُ", ur = "90. روکنے والا"},
    {ar = "الضَّارُّ", ur = "91. نقصان پہنچانے کا اختیار رکھنے والا"}, {ar = "النَّافِعُ", ur = "92. نفع پہنچانے والا"}, {ar = "النُّوْرُ", ur = "93. نور"},
    {ar = "الْهَادِيْ", ur = "94. ہدایت دینے والا"}, {ar = "الْبَدِيْعُ", ur = "95. بے مثال پیدا کرنے والا"}, {ar = "الْبَاقِيْ", ur = "96. ہمیشہ باقی رہنے والا"},
    {ar = "الْوَارِثُ", ur = "97. سب کا وارث"}, {ar = "الرَّشِيْدُ", ur = "98. سیدھی راہ دکھانے والا"}, {ar = "الصَّبُوْرُ", ur = "99. بڑے صبر والا"}
  }
  showOverlayDialog("99 Asma-ul-Husna", function(body, c)
    for _, item in ipairs(names) do
      local card = createCardContainer(c)
      local tv = TextView(ctx)
      tv.setText(tostring(item.ar or "") .. "\n" .. tostring(item.ur or ""))
      tv.setTextColor(c.text)
      tv.setTextSize(savedFontSize)
      card.addView(tv)

      local cleanMeaning = tostring(item.ur or ""):gsub("^%d+%.%s*", "")
      local btnListen = createStyledButton("Listen (Arabic & Urdu)", c.accent, c.btnText)
      btnListen.setOnClickListener(View.OnClickListener{
        onClick = function() speakArabicThenUrdu(item.ar, cleanMeaning, nil) end
      })
      card.addView(btnListen)

      local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function() shareOnWhatsApp("Asma-ul-Husna:\n" .. tostring(item.ar or "") .. "\n" .. tostring(item.ur or "") .. "\n\nShared via Islamic Hub Pro") end
      })
      card.addView(btnShare)

      body.addView(card)
    end
  end)
end

local function openIslamicCalendarGuide()
  local months = {
    {title = "1. Muharram (مُحَرَّم)", desc = "Islami saal ka pehla aur hurmat wala mahina. 10 Muharram ko Youm-e-Ashura hota hai jis din roza rakhne ki bari fazilat hai."},
    {title = "2. Safar (صَفَر)", desc = "Islami saal ka doosra mahina. Islam mein is mahine ke bare mein kisi bhi tarah ki bad-shaguni ki koi haqeeqat nahi."},
    {title = "3. Rabi-ul-Awwal (رَبِیْعُ الْاَوَّل)", desc = "Islami saal ka teesra mahina, jis mein Khatam-un-Nabiyyin Hazrat Muhammad Mustafa (Sallallahu Alaihi Wasallam) ki wiladat aur hijrat ke aham waqiat pesh aaye."},
    {title = "4. Rabi-us-Sani (رَبِیْعُ الثَّانِی)", desc = "Islami saal ka chautha mahina."},
    {title = "5. Jumada-ul-Ula (جُمَادَى الْاُوْلٰى)", desc = "Islami saal ka paanchwan mahina."},
    {title = "6. Jumada-us-Saniya (جُمَادَى الثَّانِیَة)", desc = "Islami saal ka chhata mahina."},
    {title = "7. Rajab (رَجَب)", desc = "Hurmat wale char mahinon mein se ek aham mahina. Is mahine mein Waqia-e-Mairaj pesh aaya."},
    {title = "8. Sha'ban (شَعْبَان)", desc = "Ramzan se pehle ka mahina. 15 Sha'ban ki raat (Shab-e-Barat) ko Allah Ta'ala ki taraf se maghfirat aur rehmat ka khaas nuzool hota hai."},
    {title = "9. Ramadan (رَمَضَان)", desc = "Quran-e-Majeed ke nuzool aur farz rozon ka babarkat mahina. Is ke aakhri ashray ki taaq raaton mein Laylat-ul-Qadr hai jo hazar mahinon se behtar hai."},
    {title = "10. Shawwal (شَوَّال)", desc = "1 Shawwal ko Eid-ul-Fitr manayi jaati hai. Is mahine mein 6 nafli roze rakhne par poore saal ke rozon ka sawab milta hai."},
    {title = "11. Dhul-Qa'dah (ذُو الْقَعْدَة)", desc = "Hurmat wale mahinon mein se ek mahina aur Hajj ke mahinon ka aaghaz."},
    {title = "12. Dhul-Hijjah (ذُو الْحِجَّة)", desc = "Hajj aur Qurbani ka mahina. 9 Dhul-Hijjah ko Youm-e-Arafah aur 10 Dhul-Hijjah ko Eid-ul-Adha manayi jaati hai."}
  }

  showOverlayDialog("Islamic Months & Dates", function(body, c)
    for _, m in ipairs(months) do
      local card = createCardContainer(c)
      local tvT = TextView(ctx)
      tvT.setText(m.title)
      tvT.setTextColor(c.accent)
      tvT.setTextSize(17)
      tvT.setTypeface(nil, Typeface.BOLD)
      card.addView(tvT)

      local tvD = TextView(ctx)
      tvD.setText("\n" .. m.desc)
      tvD.setTextColor(c.text)
      tvD.setTextSize(savedFontSize)
      card.addView(tvD)

      local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
      btnShare.setOnClickListener(View.OnClickListener{
        onClick = function() shareOnWhatsApp(m.title .. "\n\n" .. m.desc .. "\n\nShared via Islamic Hub Pro") end
      })
      card.addView(btnShare)

      body.addView(card)
    end
  end)
end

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

local function parseMinutesOfDay(hhmmStr)
  local h, m = tostring(hhmmStr or ""):match("(%d+):(%d+)")
  if not h or not m then return nil end
  return tonumber(h) * 60 + tonumber(m)
end

local function computeNextNamazCountdown(timingsObj)
  if not timingsObj then return "Next Prayer: --:--" end
  local nowMin = nil
  pcall(function()
    local cal = Calendar.getInstance()
    nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
  end)
  if not nowMin then return "Next Prayer: --:--" end

  local order = {
    {name = "Fajr", key = "Fajr"},
    {name = "Dhuhr", key = "Dhuhr"},
    {name = "Asr", key = "Asr"},
    {name = "Maghrib (Iftar)", key = "Maghrib"},
    {name = "Isha", key = "Isha"}
  }

  for _, item in ipairs(order) do
    local rawT = timingsObj.optString(item.key, "")
    local pMin = parseMinutesOfDay(rawT)
    if pMin and pMin > nowMin then
      local diff = pMin - nowMin
      local hrs = math.floor(diff / 60)
      local mins = diff % 60
      return string.format("Next: %s (%s) in %dh %dm", item.name, rawT:match("(%d+:%d+)") or rawT, hrs, mins)
    end
  end

  local fajrRaw = timingsObj.optString("Fajr", "05:00")
  local fajrMin = parseMinutesOfDay(fajrRaw) or 300
  local diffNext = (24 * 60 - nowMin) + fajrMin
  local hrsNext = math.floor(diffNext / 60)
  local minsNext = diffNext % 60
  return string.format("Next: Fajr (%s) in %dh %dm", fajrRaw:match("(%d+:%d+)") or fajrRaw, hrsNext, minsNext)
end

local function computeQiblaDirection(latDeg, lonDeg)
  local latVal = tonumber(latDeg) or 29.1044
  local lonVal = tonumber(lonDeg) or 70.3301
  local kaabaLat = math.rad(21.422487)
  local kaabaLon = math.rad(39.826206)
  local lat = math.rad(latVal)
  local lon = math.rad(lonVal)
  local dLon = kaabaLon - lon
  local y = math.sin(dLon) * math.cos(kaabaLat)
  local x = math.cos(lat) * math.sin(kaabaLat) - math.sin(lat) * math.cos(kaabaLat) * math.cos(dLon)
  local brng = math.deg(math.atan2(y, x))
  brng = (brng + 360) % 360

  local dirs = {"North", "North-Northeast", "Northeast", "East-Northeast", "East", "East-Southeast", "Southeast", "South-Southeast", "South", "South-Southwest", "Southwest", "West-Southwest", "West", "West-Northwest", "Northwest", "North-Northwest"}
  local idx = math.floor(((brng + 11.25) % 360) / 22.5) + 1
  return string.format("%.1f° (%s)", brng, dirs[idx] or "West")
end

-- Live Prayer Times with Countdown, Sehri/Iftar Highlight, Offline Cache & Share/Copy
local function openPrayerTimes()
  showOverlayDialog("Live Prayer Times", function(body, c)
    local etCity = EditText(ctx)
    etCity.setText(savedCity)
    etCity.setHint("City (e.g. Rajanpur, Jampur, Faisalabad, Lahore)")
    body.addView(etCity)

    local etCountry = EditText(ctx)
    etCountry.setText(savedCountry)
    etCountry.setHint("Country (e.g. Pakistan)")
    body.addView(etCountry)

    local btnAutoRefresh = createStyledButton("Refresh Live Location & Timings", c.accent, c.btnText)
    body.addView(btnAutoRefresh)

    local btnFetch = createStyledButton("Get Timings for Entered City", c.card, c.text)
    body.addView(btnFetch)

    local btnShareTimings = createStyledButton("Share All Timings on WhatsApp", c.card, c.text)
    btnShareTimings.setVisibility(View.GONE)
    body.addView(btnShareTimings)

    local btnCopyTimings = createStyledButton("Copy All Timings", c.card, c.text)
    btnCopyTimings.setVisibility(View.GONE)
    body.addView(btnCopyTimings)

    local cardsContainer = LinearLayout(ctx)
    cardsContainer.setOrientation(LinearLayout.VERTICAL)
    body.addView(cardsContainer)

    local latestSummaryText = ""

    local function addSwipeCard(label, value, highlight)
      local card = createCardContainer(c)
      if highlight then
        pcall(function()
          local gd = GradientDrawable()
          gd.setColor(c.card)
          gd.setCornerRadius(16)
          gd.setStroke(4, c.accent)
          card.setBackground(gd)
        end)
      end
      local tv = TextView(ctx)
      tv.setText(label .. ": " .. value)
      tv.setTextColor(highlight and c.accent or c.text)
      if highlight then tv.setTypeface(nil, Typeface.BOLD) end
      tv.setTextSize(savedFontSize)
      card.addView(tv)
      cardsContainer.addView(card)
    end

    local function renderTimingsData(json, cityLabel, countryLabel, fallbackLat, fallbackLon, fromCache)
      cardsContainer.removeAllViews()
      btnShareTimings.setVisibility(View.GONE)
      btnCopyTimings.setVisibility(View.GONE)

      if json and json.has("data") then
        local data = json.optJSONObject("data")
        local t = data and data.optJSONObject("timings")
        local dateObj = data and data.optJSONObject("date")
        local hijri = dateObj and dateObj.optJSONObject("hijri")
        local meta = data and data.optJSONObject("meta")

        if not t then
          addSwipeCard("Notice", "Invalid prayer timings data.", false)
          return
        end

        local lat = fallbackLat or 29.1044
        local lon = fallbackLon or 70.3301
        if meta then
          local mLat = tonumber(meta.optString("latitude", "")) or meta.optDouble("latitude", lat)
          local mLon = tonumber(meta.optString("longitude", "")) or meta.optDouble("longitude", lon)
          if mLat then lat = mLat end
          if mLon then lon = mLon end
        end
        local qiblaStr = computeQiblaDirection(lat, lon)

        local hijriStr = ""
        if hijri then
          local hDay = hijri.optString("day", "")
          local hMonthObj = hijri.optJSONObject("month")
          local hMonth = hMonthObj and hMonthObj.optString("en", "") or ""
          local hYear = hijri.optString("year", "")
          hijriStr = trimStr(hDay .. " " .. hMonth .. " " .. hYear .. " AH")
        end

        local sunriseRaw = t.optString("Sunrise", "--:--")
        local dhuhrRaw = t.optString("Dhuhr", "--:--")
        local ishraqTime = shiftTimeMinutes(sunriseRaw, 15)
        local zawalStart = shiftTimeMinutes(dhuhrRaw, -15)
        local zawalEnd = shiftTimeMinutes(dhuhrRaw, 0)
        local asrLabel = (savedAsrSchool == 1) and "Asr (Hanafi)" or "Asr (Shafi)"
        local nextCountdownStr = computeNextNamazCountdown(t)
        local sehriVal = t.optString("Imsak", "--:--")
        local iftarVal = t.optString("Maghrib", "--:--")

        addSwipeCard("Countdown", nextCountdownStr .. (fromCache and " [Offline Cache]" or ""), true)
        addSwipeCard("Sehri (Imsak) & Iftar (Maghrib)", "Sehri: " .. sehriVal .. "  |  Iftar: " .. iftarVal, true)
        addSwipeCard("Location", cityLabel .. ", " .. countryLabel, false)
        if hijriStr ~= "" then
          addSwipeCard("Hijri Date", hijriStr, false)
        end
        addSwipeCard("Fajr", t.optString("Fajr", "--:--"), false)
        addSwipeCard("Sunrise", sunriseRaw, false)
        addSwipeCard("Ishraq", ishraqTime, false)
        addSwipeCard("Zawal Time (Makrooh)", zawalStart .. " to " .. zawalEnd, false)
        addSwipeCard("Dhuhr", dhuhrRaw, false)
        addSwipeCard(asrLabel, t.optString("Asr", "--:--"), false)
        addSwipeCard("Sunset", t.optString("Sunset", "--:--"), false)
        addSwipeCard("Isha", t.optString("Isha", "--:--"), false)
        addSwipeCard("Qibla Direction", qiblaStr, false)

        latestSummaryText = "Prayer Timings (" .. cityLabel .. ", " .. countryLabel .. ")\n" ..
          nextCountdownStr .. "\n" ..
          "Sehri (Imsak): " .. sehriVal .. " | Iftar (Maghrib): " .. iftarVal .. "\n" ..
          "Fajr: " .. t.optString("Fajr", "--:--") .. "\n" ..
          "Sunrise: " .. sunriseRaw .. " | Ishraq: " .. ishraqTime .. "\n" ..
          "Dhuhr: " .. dhuhrRaw .. "\n" ..
          asrLabel .. ": " .. t.optString("Asr", "--:--") .. "\n" ..
          "Maghrib: " .. iftarVal .. "\n" ..
          "Isha: " .. t.optString("Isha", "--:--") .. "\n" ..
          "Qibla: " .. qiblaStr

        btnShareTimings.setVisibility(View.VISIBLE)
        btnCopyTimings.setVisibility(View.VISIBLE)
        btnShareTimings.setOnClickListener(View.OnClickListener{
          onClick = function() shareOnWhatsApp(latestSummaryText .. "\n\nShared via Islamic Hub Pro") end
        })
        btnCopyTimings.setOnClickListener(View.OnClickListener{
          onClick = function() copyToClipboard(latestSummaryText, "Prayer Timings") end
        })
      else
        addSwipeCard("Notice", "City not found. Please check spelling.", false)
      end
    end

    local function tryLoadOfflineCache()
      local cachedRaw = prefs.getString("cached_timings_json", "")
      local cachedCity = prefs.getString("cached_timings_city", savedCity)
      local cachedCountry = prefs.getString("cached_timings_country", savedCountry)
      if cachedRaw ~= "" then
        local okC, jsonC = pcall(function() return JSONObject(cachedRaw) end)
        if okC and jsonC and jsonC.has("data") then
          renderTimingsData(jsonC, cachedCity, cachedCountry, savedLat, savedLon, true)
          return true
        end
      end
      return false
    end

    local function saveOfflineCache(rawStr, cLabel, coLabel)
      if rawStr and tostring(rawStr) ~= "" then
        pcall(function()
          editor.putString("cached_timings_json", tostring(rawStr))
            .putString("cached_timings_city", tostring(cLabel))
            .putString("cached_timings_country", tostring(coLabel))
            .apply()
        end)
      end
    end

    local function fetchByCoords(lat, lon, cityLabel, countryLabel)
      cardsContainer.removeAllViews()
      addSwipeCard("Status", "Fetching timings for " .. tostring(cityLabel) .. "...", false)
      local url = "https://api.aladhan.com/v1/timings?latitude=" .. tostring(lat) .. "&longitude=" .. tostring(lon) .. "&method=1&school=" .. tostring(savedAsrSchool)
      httpGet(url, function(res, err)
        if not res then
          if tryLoadOfflineCache() then
            showToast("Showing offline cached timings")
            return
          end
          cardsContainer.removeAllViews()
          addSwipeCard("Network Error", tostring(err or "Check error"), false)
          local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
          btnRetry.setOnClickListener(View.OnClickListener{
            onClick = function() fetchByCoords(lat, lon, cityLabel, countryLabel) end
          })
          cardsContainer.addView(btnRetry)
          return
        end
        local ok, json = pcall(function() return JSONObject(res) end)
        if ok and json and json.has("data") then
          saveOfflineCache(res, cityLabel, countryLabel)
          renderTimingsData(json, cityLabel, countryLabel, lat, lon, false)
        else
          if tryLoadOfflineCache() then return end
          cardsContainer.removeAllViews()
          addSwipeCard("Notice", "Could not read prayer timings response.", false)
        end
      end)
    end

    local function fetchByCity(city, country)
      cardsContainer.removeAllViews()
      local cleanCity = trimStr(city)
      local cleanCountry = trimStr(country)
      if cleanCity == "" then cleanCity = "Rajanpur" end
      if cleanCountry == "" then cleanCountry = "Pakistan" end

      addSwipeCard("Status", "Fetching timings for " .. cleanCity .. "...", false)

      local url = "https://api.aladhan.com/v1/timingsByCity?city=" .. urlEncodeParam(cleanCity) .. "&country=" .. urlEncodeParam(cleanCountry) .. "&method=1&school=" .. tostring(savedAsrSchool)
      httpGet(url, function(res, err)
        if not res then
          if tryLoadOfflineCache() then
            showToast("Showing offline cached timings")
            return
          end
          cardsContainer.removeAllViews()
          addSwipeCard("Network Error", tostring(err or "Check error"), false)
          local btnRetry = createStyledButton("Retry / Dobara Koshish Karein", c.accent, c.btnText)
          btnRetry.setOnClickListener(View.OnClickListener{
            onClick = function() fetchByCity(cleanCity, cleanCountry) end
          })
          cardsContainer.addView(btnRetry)
          return
        end

        local ok, json = pcall(function() return JSONObject(res) end)
        if ok and json and json.has("data") then
          saveOfflineCache(res, cleanCity, cleanCountry)
          renderTimingsData(json, cleanCity, cleanCountry, savedLat, savedLon, false)
        else
          if tryLoadOfflineCache() then return end
          cardsContainer.removeAllViews()
          addSwipeCard("Notice", "City not found or invalid response. Please check city/country spelling.", false)
        end
      end)
    end

    local function runAutoLocationFlow(forceFresh)
      cardsContainer.removeAllViews()
      addSwipeCard("Location", "Detecting current GPS / Network location...", false)
      refreshCurrentLocation(forceFresh, function(okLoc, cName, coName, lat, lon, note)
        etCity.setText(cName or savedCity)
        etCountry.setText(coName or savedCountry)
        if note and not okLoc then
          showToast(note)
        end
        if lat and lon then
          fetchByCoords(lat, lon, cName or savedCity, coName or savedCountry)
        else
          fetchByCity(cName or savedCity, coName or savedCountry)
        end
      end)
    end

    btnAutoRefresh.setOnClickListener(View.OnClickListener{
      onClick = function() runAutoLocationFlow(true) end
    })

    btnFetch.setOnClickListener(View.OnClickListener{
      onClick = function()
        savedCity = trimStr(etCity.getText().toString())
        savedCountry = trimStr(etCountry.getText().toString())
        if savedCity == "" then savedCity = "Rajanpur" end
        if savedCountry == "" then savedCountry = "Pakistan" end
        pcall(function() editor.putString("city", savedCity).putString("country", savedCountry).apply() end)
        fetchByCity(savedCity, savedCountry)
      end
    })

    if savedAutoLocation then
      runAutoLocationFlow(false)
    else
      fetchByCity(savedCity, savedCountry)
    end
  end)
end

local function openZakatCalculator()
  showOverlayDialog("Zakat Calculator (2.5%)", function(body, c)
    local infoTv = TextView(ctx)
    infoTv.setText("Enter your total eligible savings, gold/silver value, and business assets (after deducting immediate debts):")
    infoTv.setTextColor(c.subtext)
    infoTv.setTextSize(15)
    body.addView(infoTv)

    local etCash = EditText(ctx)
    etCash.setHint("Cash & Bank Balance")
    etCash.setInputType(8194)
    body.addView(etCash)

    local etGold = EditText(ctx)
    etGold.setHint("Gold & Silver Value")
    etGold.setInputType(8194)
    body.addView(etGold)

    local etBusiness = EditText(ctx)
    etBusiness.setHint("Business Goods / Investments")
    etBusiness.setInputType(8194)
    body.addView(etBusiness)

    local etDebt = EditText(ctx)
    etDebt.setHint("Debts / Liabilities to Deduct")
    etDebt.setInputType(8194)
    body.addView(etDebt)

    local btnCalc = createStyledButton("Calculate Zakat", c.accent, c.btnText)
    body.addView(btnCalc)

    local resCard = createCardContainer(c)
    local tvResult = TextView(ctx)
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

local function openDigitalTasbeeh()
  local function getZikrList()
    local raw = prefs.getString("tasbeeh_list_json", "")
    local ok, arr = pcall(function() return JSONArray(raw) end)
    if ok and arr and arr.length() > 0 then
      local list = {}
      for i = 0, arr.length() - 1 do
        table.insert(list, arr.optString(i, "Zikr"))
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
    pcall(function() editor.putString("tasbeeh_list_json", arr.toString()).apply() end)
  end

  local function getTodayKey()
    local okSdf, sdf = pcall(function() return SimpleDateFormat("yyyy-MM-dd", Locale.US) end)
    if okSdf and sdf then
      return "tasbeeh_today_" .. tostring(sdf.format(Date()))
    end
    return "tasbeeh_today_default"
  end

  local function recordHistoryIncrement(delta)
    pcall(function()
      local rawH = prefs.getString("tasbeeh_history_json", "{}")
      local okH, objH = pcall(function() return JSONObject(rawH) end)
      if not okH or not objH then objH = JSONObject() end
      local sdf = SimpleDateFormat("yyyy-MM-dd", Locale.US)
      local dateStr = tostring(sdf.format(Date()))
      local cur = objH.optInt(dateStr, 0) + delta
      if cur < 0 then cur = 0 end
      objH.put(dateStr, cur)
      editor.putString("tasbeeh_history_json", objH.toString()).apply()
    end)
  end

  local zikrList = getZikrList()
  local activeZikr = prefs.getString("tasbeeh_active_zikr", zikrList[1] or "SubhanAllah")
  if trimStr(activeZikr) == "" then activeZikr = zikrList[1] or "SubhanAllah" end
  local soundEnabled = prefs.getBoolean("tasbeeh_sound", true)

  showOverlayDialog("Digital Tasbeeh Counter", function(body, c)
    local function getCountFor(name)
      return prefs.getInt("zikr_cnt_" .. tostring(name or "Zikr"), 0)
    end
    local function setCountFor(name, val)
      pcall(function() editor.putInt("zikr_cnt_" .. tostring(name or "Zikr"), val).apply() end)
    end
    local function getTargetFor(name)
      return prefs.getInt("zikr_tgt_" .. tostring(name or "Zikr"), 33)
    end
    local function setTargetFor(name, val)
      pcall(function() editor.putInt("zikr_tgt_" .. tostring(name or "Zikr"), val).apply() end)
    end

    local statsCard = createCardContainer(c)
    local tvStats = TextView(ctx)
    tvStats.setTextColor(c.subtext)
    tvStats.setTextSize(14)
    statsCard.addView(tvStats)

    local tvDisplay = TextView(ctx)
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
      pcall(function() editor.putInt(tKey, todayTotal).putInt("tasbeeh_lifetime_total", lifetimeTotal).apply() end)
      recordHistoryIncrement(1)

      refreshUI()

      local reached = (tgt > 0 and cnt == tgt)
      pcall(function()
        local vib = ctx.getSystemService(Context.VIBRATOR_SERVICE)
        if vib then
          if reached then vib.vibrate(280) else vib.vibrate(25) end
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

    local btnCount = createStyledButton("Tap to Count (+1)", c.accent, c.btnText)
    btnCount.setPadding(30, 56, 30, 56)
    btnCount.setOnClickListener(View.OnClickListener{
      onClick = function() incrementCount() end
    })
    body.addView(btnCount)

    local btnUndo = createStyledButton("Undo / Minus (-1)", c.card, c.text)
    btnUndo.setOnClickListener(View.OnClickListener{
      onClick = function()
        local cnt = getCountFor(activeZikr)
        if cnt > 0 then
          setCountFor(activeZikr, cnt - 1)
          local tKey = getTodayKey()
          local todayTotal = math.max(0, prefs.getInt(tKey, 0) - 1)
          local lifetimeTotal = math.max(0, prefs.getInt("tasbeeh_lifetime_total", 0) - 1)
          pcall(function() editor.putInt(tKey, todayTotal).putInt("tasbeeh_lifetime_total", lifetimeTotal).apply() end)
          recordHistoryIncrement(-1)
          refreshUI()
          showToast("Count decreased by 1")
        else
          showToast("Count is already 0")
        end
      end
    })
    body.addView(btnUndo)

    local btnHistory = createStyledButton("View Tasbeeh History", c.card, c.text)
    btnHistory.setOnClickListener(View.OnClickListener{
      onClick = function()
        showOverlayDialog("Tasbeeh History", function(hBody, hc)
          local rawH = prefs.getString("tasbeeh_history_json", "{}")
          local okH, objH = pcall(function() return JSONObject(rawH) end)
          local dates = {}
          if okH and objH then
            pcall(function()
              local it = objH.keys()
              while it and it.hasNext() do
                local k = tostring(it.next())
                table.insert(dates, {d = k, v = objH.optInt(k, 0)})
              end
            end)
          end
          table.sort(dates, function(a, b) return a.d > b.d end)

          local sumCard = createCardContainer(hc)
          local tvSum = TextView(ctx)
          tvSum.setText("Lifetime Total: " .. tostring(prefs.getInt("tasbeeh_lifetime_total", 0)) .. "\nToday's Total: " .. tostring(prefs.getInt(getTodayKey(), 0)))
          tvSum.setTextColor(hc.accent)
          tvSum.setTextSize(16)
          tvSum.setTypeface(nil, Typeface.BOLD)
          sumCard.addView(tvSum)
          hBody.addView(sumCard)

          if #dates == 0 then
            local tvNo = TextView(ctx)
            tvNo.setText("No daily history recorded yet.")
            tvNo.setTextColor(hc.subtext)
            tvNo.setTextSize(15)
            hBody.addView(tvNo)
            return
          end

          for _, row in ipairs(dates) do
            local rCard = createCardContainer(hc)
            local tvR = TextView(ctx)
            tvR.setText(row.d .. "  :  " .. tostring(row.v) .. " counts")
            tvR.setTextColor(hc.text)
            tvR.setTextSize(savedFontSize)
            rCard.addView(tvR)
            hBody.addView(rCard)
          end
        end)
      end
    })
    body.addView(btnHistory)

    local lblZikr = TextView(ctx)
    lblZikr.setText("\nSelect Zikr / Wazifa:")
    lblZikr.setTextColor(c.text)
    body.addView(lblZikr)

    local spZikr = Spinner(ctx)
    local zikrInitDone = false
    local function reloadSpinner()
      zikrInitDone = false
      zikrList = getZikrList()
      spZikr.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, zikrList))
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
        if not zikrInitDone then
          zikrInitDone = true
          return
        end
        activeZikr = zikrList[pos + 1] or zikrList[1] or "SubhanAllah"
        pcall(function() editor.putString("tasbeeh_active_zikr", activeZikr).apply() end)
        refreshUI()
      end,
      onNothingSelected = function() end
    })
    body.addView(spZikr)

    local btnAddZikr = createStyledButton("Add Custom Zikr", c.card, c.text)
    btnAddZikr.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(ctx)
        input.setHint("Enter Zikr (e.g. Ya Hayyu Ya Qayyum)")
        local aDlg = newJieshuoDialog("Add Custom Zikr")
        aDlg.setView(input)
        aDlg.setPositiveButton("Save", DialogInterface.OnClickListener{
          onClick = function()
            local newName = trimStr(input.getText().toString())
            if newName ~= "" then
              table.insert(zikrList, newName)
              saveZikrList(zikrList)
              activeZikr = newName
              pcall(function() editor.putString("tasbeeh_active_zikr", activeZikr).apply() end)
              reloadSpinner()
              refreshUI()
              showToast("Added: " .. newName)
            else
              showToast("Please enter a valid zikr")
            end
          end
        })
        aDlg.setNegativeButton("Cancel", nil)
        pcall(function() aDlg.show() end)
      end
    })
    body.addView(btnAddZikr)

    local btnCustomTarget = createStyledButton("Set Target (33 / 100 / Custom)", c.card, c.text)
    btnCustomTarget.setOnClickListener(View.OnClickListener{
      onClick = function()
        local input = EditText(ctx)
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
        pcall(function() tDlg.show() end)
      end
    })
    body.addView(btnCustomTarget)

    local btnSoundToggle = createStyledButton("Tap Click Sound: " .. (soundEnabled and "ON" or "OFF"), c.card, c.text)
    btnSoundToggle.setOnClickListener(View.OnClickListener{
      onClick = function()
        soundEnabled = not soundEnabled
        pcall(function() editor.putBoolean("tasbeeh_sound", soundEnabled).apply() end)
        btnSoundToggle.setText("Tap Click Sound: " .. (soundEnabled and "ON" or "OFF"))
      end
    })
    body.addView(btnSoundToggle)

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

local function openBookmarksMenu()
  local categories = {"All", "Quran", "Hadith", "Dua", "Ambiya", "Seerah", "Custom", "General"}
  local selectedCat = "All"

  showOverlayDialog("My Bookmarks", function(body, c, dlg)
    local lblCat = TextView(ctx)
    lblCat.setText("Filter by Category:")
    lblCat.setTextColor(c.text)
    body.addView(lblCat)

    local spCat = Spinner(ctx)
    spCat.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, categories))
    body.addView(spCat)

    local listContainer = LinearLayout(ctx)
    listContainer.setOrientation(LinearLayout.VERTICAL)
    body.addView(listContainer)

    local function renderBookmarksList()
      listContainer.removeAllViews()
      local arr = getBookmarks()
      local shownCount = 0

      for i = arr.length() - 1, 0, -1 do
        pcall(function()
          local obj = arr.getJSONObject(i)
          local catName = obj.optString("category", "General")
          if selectedCat == "All" or catName == selectedCat then
            shownCount = shownCount + 1
            local card = createCardContainer(c)
            local tvT = TextView(ctx)
            tvT.setText("[" .. catName .. "] " .. obj.optString("title", ""))
            tvT.setTextColor(c.accent)
            tvT.setTextSize(16)
            tvT.setTypeface(nil, Typeface.BOLD)
            card.addView(tvT)

            local tvC = TextView(ctx)
            tvC.setText("\n" .. obj.optString("content", ""))
            tvC.setTextColor(c.text)
            tvC.setTextSize(savedFontSize)
            card.addView(tvC)

            local btnCopy = createStyledButton("Copy", c.bg, c.text)
            btnCopy.setOnClickListener(View.OnClickListener{
              onClick = function() copyToClipboard(obj.optString("title", "") .. "\n\n" .. obj.optString("content", "")) end
            })
            card.addView(btnCopy)

            local btnShare = createStyledButton("Share on WhatsApp", c.bg, c.text)
            btnShare.setOnClickListener(View.OnClickListener{
              onClick = function() shareOnWhatsApp(obj.optString("title", "") .. "\n\n" .. obj.optString("content", "") .. "\n\nShared via Islamic Hub Pro") end
            })
            card.addView(btnShare)

            local idxToRemove = i
            local btnRemove = createStyledButton("Remove Bookmark", c.bg, c.text)
            btnRemove.setOnClickListener(View.OnClickListener{
              onClick = function()
                removeBookmarkAt(idxToRemove)
                showToast("Bookmark removed")
                renderBookmarksList()
              end
            })
            card.addView(btnRemove)

            listContainer.addView(card)
          end
        end)
      end

      if shownCount == 0 then
        local tvEmpty = TextView(ctx)
        tvEmpty.setText("No bookmarks found in category: " .. selectedCat)
        tvEmpty.setTextColor(c.subtext)
        tvEmpty.setTextSize(16)
        listContainer.addView(tvEmpty)
      end
    end

    spCat.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
      onItemSelected = function(parent, view, pos)
        selectedCat = categories[pos + 1] or "All"
        renderBookmarksList()
      end,
      onNothingSelected = function() end
    })

    renderBookmarksList()

    local btnClear = createStyledButton("Clear All Bookmarks", c.card, c.text)
    btnClear.setOnClickListener(View.OnClickListener{
      onClick = function()
        pcall(function() editor.putString("bookmarks_json", "[]").apply() end)
        showToast("All bookmarks cleared")
        safeDismissDialog(dlg)
      end
    })
    body.addView(btnClear)
  end)
end

local function openSettings()
  showOverlayDialog("Settings", function(body, c, dlg)
    local lblAutoLoc = TextView(ctx)
    lblAutoLoc.setText("Automatic GPS / Location Refresh:")
    lblAutoLoc.setTextColor(c.text)
    body.addView(lblAutoLoc)

    local btnAutoLocToggle = createStyledButton("Auto Location Refresh: " .. (savedAutoLocation and "ON" or "OFF"), c.card, c.text)
    btnAutoLocToggle.setOnClickListener(View.OnClickListener{
      onClick = function()
        savedAutoLocation = not savedAutoLocation
        pcall(function() editor.putBoolean("auto_location", savedAutoLocation).apply() end)
        btnAutoLocToggle.setText("Auto Location Refresh: " .. (savedAutoLocation and "ON" or "OFF"))
        if savedAutoLocation then
          refreshCurrentLocation(true, nil)
        else
          stopLocationUpdates()
        end
      end
    })
    body.addView(btnAutoLocToggle)

    local lblTr = TextView(ctx)
    lblTr.setText("\nSelect Urdu Translator:")
    lblTr.setTextColor(c.text)
    body.addView(lblTr)

    local trIds = {"ur.jalandhry", "ur.maududi", "ur.ahmedali", "ur.qadri", "ur.junagarhi"}
    local trNames = {"Fateh Muhammad Jalandhry", "Abul A'la Maududi", "Ahmed Ali", "Tahir ul Qadri", "Muhammad Junagarhi"}
    local spTr = Spinner(ctx)
    spTr.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, trNames))
    for i, id in ipairs(trIds) do
      if id == savedTranslator then spTr.setSelection(i - 1) end
    end
    body.addView(spTr)

    local lblUrVoice = TextView(ctx)
    lblUrVoice.setText("\nUrdu Translation Audio Voice:")
    lblUrVoice.setTextColor(c.text)
    body.addView(lblUrVoice)

    local voiceIds = {"mp3", "tts"}
    local voiceNames = {"Human Voice (Jalandhry MP3 / TTS for others)", "Selected Translator Voice (Urdu TTS)"}
    local spUrVoice = Spinner(ctx)
    spUrVoice.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, voiceNames))
    for i, id in ipairs(voiceIds) do
      if id == savedUrduAudioMode then spUrVoice.setSelection(i - 1) end
    end
    body.addView(spUrVoice)

    local lblTaf = TextView(ctx)
    lblTaf.setText("\nSelect Urdu Tafseer:")
    lblTaf.setTextColor(c.text)
    body.addView(lblTaf)

    local tafIds = {"ur-tafsir-ibn-kathir", "ur-tafsir-bayan-ul-quran", "ur-tazkirul-quran"}
    local tafNames = {
      "Tafseer Ibn-e-Kaseer (Urdu)",
      "Bayan-ul-Quran (Dr. Israr Ahmad)",
      "Tazkirul Quran (Maulana Wahiduddin Khan)"
    }
    local spTaf = Spinner(ctx)
    spTaf.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, tafNames))
    for i, id in ipairs(tafIds) do
      if id == savedTafseer then spTaf.setSelection(i - 1) end
    end
    body.addView(spTaf)

    local lblMode = TextView(ctx)
    lblMode.setText("\nQuran Playback and Tafseer Mode:")
    lblMode.setTextColor(c.text)
    body.addView(lblMode)

    local modeIds = {"ar", "ar_ur", "ar_ur_tafseer"}
    local modeNames = {
      "Arabic Tilawat Only",
      "Arabic Tilawat + Urdu Translation",
      "Arabic Tilawat + Urdu Translation + Tafseer"
    }
    local spMode = Spinner(ctx)
    spMode.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, modeNames))
    for i, id in ipairs(modeIds) do
      if id == savedPlaybackMode then spMode.setSelection(i - 1) end
    end
    body.addView(spMode)

    local lblAsr = TextView(ctx)
    lblAsr.setText("\nAsr Prayer Calculation Method:")
    lblAsr.setTextColor(c.text)
    body.addView(lblAsr)

    local asrSchools = {1, 0}
    local asrNames = {"Hanafi (Standard Pakistan / India)", "Shafi / Maliki / Hanbali"}
    local spAsr = Spinner(ctx)
    spAsr.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, asrNames))
    if savedAsrSchool == 0 then spAsr.setSelection(1) else spAsr.setSelection(0) end
    body.addView(spAsr)

    local lblFont = TextView(ctx)
    lblFont.setText("\nText Font Size:")
    lblFont.setTextColor(c.text)
    body.addView(lblFont)

    local fontSizes = {16, 19, 22, 26}
    local fontLabels = {"Small (16)", "Medium (19)", "Large (22)", "Extra Large (26)"}
    local spFont = Spinner(ctx)
    spFont.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, fontLabels))
    for i, sz in ipairs(fontSizes) do
      if sz == savedFontSize then spFont.setSelection(i - 1) end
    end
    body.addView(spFont)

    local lblTheme = TextView(ctx)
    lblTheme.setText("\nApp Theme:")
    lblTheme.setTextColor(c.text)
    body.addView(lblTheme)

    local themeIds = {"dark", "light"}
    local themeNames = {"Dark Mode", "Light Mode"}
    local spTheme = Spinner(ctx)
    spTheme.setAdapter(ArrayAdapter(ctx, android.R.layout.simple_spinner_dropdown_item, themeNames))
    if savedTheme == "light" then spTheme.setSelection(1) else spTheme.setSelection(0) end
    body.addView(spTheme)

    local btnSave = createStyledButton("Save Settings", c.accent, c.btnText)
    btnSave.setOnClickListener(View.OnClickListener{
      onClick = function()
        savedTranslator = trIds[spTr.getSelectedItemPosition() + 1] or "ur.jalandhry"
        savedUrduAudioMode = voiceIds[spUrVoice.getSelectedItemPosition() + 1] or "mp3"
        savedTafseer = tafIds[spTaf.getSelectedItemPosition() + 1] or "ur-tafsir-ibn-kathir"
        savedPlaybackMode = modeIds[spMode.getSelectedItemPosition() + 1] or "ar_ur"
        savedAsrSchool = asrSchools[spAsr.getSelectedItemPosition() + 1] or 1
        savedFontSize = fontSizes[spFont.getSelectedItemPosition() + 1] or 19
        savedTheme = themeIds[spTheme.getSelectedItemPosition() + 1] or "dark"

        pcall(function()
          editor.putString("translator", savedTranslator)
            .putString("urdu_audio_mode", savedUrduAudioMode)
            .putString("tafseer", savedTafseer)
            .putString("playback_mode", savedPlaybackMode)
            .putInt("asr_school", savedAsrSchool)
            .putInt("font_size", savedFontSize)
            .putString("theme", savedTheme)
            .apply()
        end)
        showToast("Settings Saved Successfully")
      end
    })
    body.addView(btnSave)

    local devCard = createCardContainer(c)
    local devTv = TextView(ctx)
    devTv.setText("Developer Info and Community\n\nDeveloped by Hafiz Muhammad Farhan\nVersion " .. CURRENT_VERSION .. "\nTelegram: Farhan Tech Lab")
    devTv.setTextColor(c.text)
    devTv.setTextSize(15)
    devCard.addView(devTv)

    local btnCheckUpd = createStyledButton("Check for Plugin Updates", c.accent, c.btnText)
    btnCheckUpd.setOnClickListener(View.OnClickListener{
      onClick = function() checkForUpdates(true, dlg) end
    })
    devCard.addView(btnCheckUpd)

    local btnTg = createStyledButton("Join Telegram Channel (Farhan Tech Lab)", c.bg, c.text)
    btnTg.setOnClickListener(View.OnClickListener{
      onClick = function() openUrlSafeAfterDismiss(dlg, TELEGRAM_URL) end
    })
    devCard.addView(btnTg)

    local btnWaGroup = createStyledButton("Join WhatsApp Group (" .. WHATSAPP_GROUP_NAME .. ")", c.bg, c.text)
    btnWaGroup.setOnClickListener(View.OnClickListener{
      onClick = function() openUrlSafeAfterDismiss(dlg, WHATSAPP_GROUP_URL) end
    })
    devCard.addView(btnWaGroup)

    local btnWa = createStyledButton("WhatsApp Feedback", c.bg, c.text)
    btnWa.setOnClickListener(View.OnClickListener{
      onClick = function()
        local fbText = "Assalam-o-Alaikum Hafiz Muhammad Farhan! Feedback regarding Islamic Hub Pro v" .. CURRENT_VERSION .. ":"
        openUrlSafeAfterDismiss(dlg, "https://wa.me/" .. WHATSAPP_NUMBER .. "?text=" .. urlEncodeParam(fbText))
      end
    })
    devCard.addView(btnWa)

    local btnEmail = createStyledButton("Send Email Feedback (" .. FEEDBACK_EMAIL .. ")", c.bg, c.text)
    btnEmail.setOnClickListener(View.OnClickListener{
      onClick = function()
        openEmailAfterDismiss(
          dlg,
          "Feedback - Islamic Hub Pro v" .. CURRENT_VERSION,
          "Assalam-o-Alaikum Hafiz Muhammad Farhan,\n\nFeedback regarding Islamic Hub Pro v" .. CURRENT_VERSION .. ":\n"
        )
      end
    })
    devCard.addView(btnEmail)

    body.addView(devCard)
  end)
end

local function showMainMenu()
  local c = getColors()
  local dlg = newJieshuoDialog(APP_NAME .. " v" .. CURRENT_VERSION)

  local root = LinearLayout(ctx)
  root.setOrientation(LinearLayout.VERTICAL)
  root.setBackgroundColor(c.bg)
  root.setPadding(28, 28, 28, 28)

  local tvNotice = TextView(ctx)
  tvNotice.setText("Join Telegram channel Farhan Tech Lab for latest plugin updates")
  tvNotice.setTextColor(c.accent)
  tvNotice.setTextSize(14)
  tvNotice.setPadding(0, 0, 0, 14)
  tvNotice.setOnClickListener(View.OnClickListener{
    onClick = function() openUrlSafeAfterDismiss(dlg, TELEGRAM_URL) end
  })
  root.addView(tvNotice)

  local scroll = ScrollView(ctx)
  local slp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1)
  scroll.setLayoutParams(slp)

  local menuList = LinearLayout(ctx)
  menuList.setOrientation(LinearLayout.VERTICAL)

  local items = {
    {label = "Holy Quran", fn = openHolyQuranMenu},
    {label = "Hadith Books (Sihah-e-Sittah)", fn = openHadithSection},
    {label = "Ambiya Ke Qissay (25 Ambiya)", fn = openAmbiyaStoriesSection},
    {label = "Seerah-un-Nabi ﷺ (22 Topics)", fn = openSeerahSection},
    {label = "6 Kalimas & Namaz Guide", fn = openKalimasAndNamaz},
    {label = "Masnoon Duain", fn = openMasnoonDuain},
    {label = "Custom Duain & Wazaif", fn = openCustomDuainWazaif},
    {label = "99 Asma-ul-Husna", fn = openAsmaUlHusna},
    {label = "Islamic Months & Dates", fn = openIslamicCalendarGuide},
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
        stopAllAudio()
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
      stopLocationUpdates()
      safeDismissDialog(dlg)
    end
  })
  menuList.addView(btnExit)

  scroll.addView(menuList)
  root.addView(scroll)

  pcall(function()
    dlg.setView(root)
    dlg.show()
  end)

  if savedAutoLocation then
    refreshCurrentLocation(false, nil)
  end

  if not updateCheckedOnBoot then
    updateCheckedOnBoot = true
    checkForUpdates(false, dlg)
  end
end

local okStart, errStart = pcall(showMainMenu)
if not okStart then
  showToast("Startup Error: " .. tostring(errStart))
end
