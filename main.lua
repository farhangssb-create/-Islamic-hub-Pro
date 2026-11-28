require "import"
import "android.app.AlertDialog"
import "android.content.ClipData"
import "android.content.ClipboardManager"
import "android.content.Context"
import "android.content.DialogInterface"
import "android.content.Intent"
import "android.graphics.Color"
import "android.graphics.Typeface"
import "android.media.AudioAttributes"
import "android.media.MediaPlayer"
import "android.net.Uri"
import "android.os.Build"
import "android.os.Handler"
import "android.os.Looper"
import "android.os.Vibrator"
import "android.speech.tts.TextToSpeech"
import "android.speech.tts.UtteranceProgressListener"
import "android.text.Html"
import "android.text.InputType"
import "android.view.Gravity"
import "android.view.MotionEvent"
import "android.view.View"
import "android.view.WindowManager"
import "android.widget.AdapterView"
import "android.widget.ArrayAdapter"
import "android.widget.Button"
import "android.widget.EditText"
import "android.widget.LinearLayout"
import "android.widget.ListView"
import "android.widget.ScrollView"
import "android.widget.SeekBar"
import "android.widget.Spinner"
import "android.widget.TextView"
import "android.widget.Toast"
import "java.io.BufferedReader"
import "java.io.File"
import "java.io.FileOutputStream"
import "java.io.InputStreamReader"
import "java.net.URL"
import "java.net.URLEncoder"
import "java.util.HashMap"
import "java.util.Locale"
import "org.json.JSONObject"

local ctx = service or activity or this
local APP_NAME = "Islamic Hub Pro"
local CURRENT_VERSION = "3.0"
local APP_VERSION = "Version " .. CURRENT_VERSION
local VERSION_CHECK_URL = "https://raw.githubusercontent.com/farhangssb-create/-Islamic-hub-Pro/main/version.json"
local DEV_NAME = "Hafiz Muhammad Farhan"
local DEV_CREDIT = "Developed by " .. DEV_NAME
local WHATSAPP_NUMBER = "923323424042"
local TELEGRAM_URL = "https://t.me/FarhanTechLab"
local prefs = ctx.getSharedPreferences("IslamicHubPro_Prefs", Context.MODE_PRIVATE)
local uiHandler = Handler(Looper.getMainLooper())

local activePlayer = nil
local nextPlayer = nil
local nextPreloadedUrl = nil
local nextReady = false
local isPrepared = false
local timerRunnable = nil
local playToken = 0
local currentSpeedIdx = 2
local SPEED_LABELS = { "0.75x", "1.0x", "1.25x", "1.5x", "2.0x" }
local SPEED_VALUES = { 0.75, 1.0, 1.25, 1.5, 2.0 }

-- Android Text-to-Speech (TTS) Engine (Only for Hadith Books)
local ttsEngine = nil
local ttsReady = false
local ttsOnDoneCallback = nil

local function stopTTS()
    ttsOnDoneCallback = nil
    if ttsEngine ~= nil then
        pcall(function()
            ttsEngine.stop()
        end)
    end
end

local function shutdownTTS()
    ttsOnDoneCallback = nil
    if ttsEngine ~= nil then
        pcall(function()
            ttsEngine.stop()
            ttsEngine.shutdown()
        end)
        ttsEngine = nil
        ttsReady = false
    end
end

local function initTTS(onReadyCallback)
    if ttsEngine ~= nil and ttsReady then
        if onReadyCallback then onReadyCallback(true) end
        return
    end
    pcall(function()
        ttsEngine = TextToSpeech(ctx, TextToSpeech.OnInitListener{
            onInit = function(status)
                if status == TextToSpeech.SUCCESS then
                    ttsReady = true
                    pcall(function()
                        ttsEngine.setOnUtteranceProgressListener(UtteranceProgressListener{
                            onStart = function(utteranceId) end,
                            onDone = function(utteranceId)
                                local cb = ttsOnDoneCallback
                                if cb ~= nil then
                                    uiHandler.post(luajava.createProxy("java.lang.Runnable", {
                                        run = function()
                                            cb()
                                        end
                                    }))
                                end
                            end,
                            onError = function(utteranceId) end
                        })
                    end)
                    if onReadyCallback then onReadyCallback(true) end
                else
                    ttsReady = false
                    if onReadyCallback then onReadyCallback(false) end
                end
            end
        })
    end)
end

local function speakWithTTS(text, langLocale, speedVal, onDone)
    if not ttsReady or ttsEngine == nil then return false end
    ttsOnDoneCallback = onDone
    local ok = pcall(function()
        ttsEngine.stop()
        ttsEngine.setLanguage(langLocale)
        ttsEngine.setSpeechRate(speedVal or 1.0)
        local params = HashMap()
        params.put(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, "ihp_utt_" .. tostring(os.time()))
        ttsEngine.speak(text, TextToSpeech.QUEUE_FLUSH, params)
    end)
    return ok
end

local QARI_LIST = {
    { name = "1. Mishary Rashid Alafasy", id = "ar.alafasy" },
    { name = "2. Abdul Basit (Murattal)", id = "ar.abdulbasitmurattal" },
    { name = "3. Abdur-Rahman As-Sudais", id = "ar.abdurrahmaansudais" },
    { name = "4. Maher Al Muaiqly", id = "ar.mahermuaiqly" },
    { name = "5. Saud Al-Shuraim", id = "ar.saoodshuraym" },
    { name = "6. Mohamed Siddiq Al-Minshawi", id = "ar.minshawi" },
    { name = "7. Mahmoud Khalil Al-Husary", id = "ar.husary" },
    { name = "8. Abu Bakr Al-Shatri", id = "ar.shaatree" }
}
local selectedQari = QARI_LIST[prefs.getInt("saved_qari_idx", 1)] or QARI_LIST[1]

local URDU_TRANSLATORS = {
    { name = "1. Fateh Muhammad Jalandhry", id = "ur.jalandhry" },
    { name = "2. Abul A'la Maududi", id = "ur.maududi" },
    { name = "3. Ahmed Ali", id = "ur.ahmedali" },
    { name = "4. Tahir ul Qadri", id = "ur.qadri" },
    { name = "5. Muhammad Junagarhi", id = "ur.junagarhi" }
}

local URDU_TAFASEER = {
    { name = "1. Bayan-ul-Quran (Dr. Israr Ahmad)", quranComId = 159, quranEncKey = "urdu_bayan" },
    { name = "2. Tafseer-e-Usmani (Maulana Shabbir Ahmad Usmani)", quranComId = 151, quranEncKey = "urdu_usmani" },
    { name = "3. Tafseer Ibn-e-Kaseer (Urdu)", quranComId = 160, quranEncKey = "urdu_ibn_kathir" },
    { name = "4. Maarif-ul-Quran (Mufti Muhammad Shafi)", quranComId = 168, quranEncKey = "urdu_maarif" },
    { name = "5. Tafseer-e-Ahsan-ul-Bayan (Hafiz Salahuddin Yusuf)", quranComId = 164, quranEncKey = "urdu_junagarhi" },
    { name = "6. Tazkirul Quran (Maulana Wahiduddin Khan)", quranComId = 818, quranEncKey = "urdu_tazkirul" }
}

local HADITH_BOOKS = {
    { name = "1. Sahih al-Bukhari (7,563 Hadiths)", arSlug = "ara-bukhari", urSlug = "urd-bukhari", maxCount = 7563 },
    { name = "2. Sahih Muslim (7,563 Hadiths)", arSlug = "ara-muslim", urSlug = "urd-muslim", maxCount = 7563 },
    { name = "3. Jami at-Tirmidhi (3,956 Hadiths)", arSlug = "ara-tirmidhi", urSlug = "urd-tirmidhi", maxCount = 3956 },
    { name = "4. Sunan Abi Dawud (5,274 Hadiths)", arSlug = "ara-abudawud", urSlug = "urd-abudawud", maxCount = 5274 },
    { name = "5. Sunan an-Nasa'i (5,758 Hadiths)", arSlug = "ara-nasai", urSlug = "urd-nasai", maxCount = 5758 },
    { name = "6. Sunan Ibn Majah (4,341 Hadiths)", arSlug = "ara-ibnmajah", urSlug = "urd-ibnmajah", maxCount = 4341 }
}

local OFFLINE_FALLBACK_HADITHS = {
    { num = 1, arabic = "إِنَّمَا الأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى", urdu = "تمام اعمال کا دارومدار نیتوں پر ہے اور ہر شخص کو وہی ملے گا جس کی اس نے نیت کی۔" },
    { num = 2, arabic = "الدِّينُ النَّصِيحَةُ", urdu = "دین خیر خواہی کا نام ہے۔" },
    { num = 3, arabic = "خَيْرُكُمْ مَنْ تَعَلَّمَ الْقُرْآنَ وَعَلَّمَهُ", urdu = "تم میں سب سے بہتر وہ ہے جو قرآن سیکھے اور سکھائے۔" },
    { num = 4, arabic = "تَبَسُّمُكَ فِي وَجْهِ أَخِيكَ لَكَ صَدَقَةٌ", urdu = "تمہارا اپنے بھائی کے سامنے مسکرانا بھی تمہارے لیے صدقہ ہے۔" },
    { num = 5, arabic = "الطُّهُورُ شَطْرُ الإِيمَانِ", urdu = "پاکیزگی نصف ایمان ہے۔" }
}

-- Exact 60 Masnoon Duain & Azkar (Arabic + Urdu Tarjuma)
local MASNOON_DUAS = {
    { title = "1. Morning Azkar (1)", arabic = "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ", urdu = "ہم نے صبح کی اور اللہ کے ملک نے بھی صبح کی، اور تمام تعریفیں اللہ ہی کے لیے ہیں، اللہ کے سوا کوئی معبود نہیں وہ اکیلا ہے اس کا کوئی شریک نہیں۔" },
    { title = "2. Morning Azkar (Sayyid-ul-Istighfar)", arabic = "اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ، خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ", urdu = "اے اللہ! تو ہی میرا رب ہے، تیرے سوا کوئی معبود نہیں، تو نے مجھے پیدا کیا اور میں تیرا بندہ ہوں اور میں اپنی طاقت کے مطابق تیرے عہد اور وعدے پر قائم ہوں۔" },
    { title = "3. Morning & Evening Dua for Rizq and Knowledge", arabic = "اللَّهُمَّ إِنِّي أَسْأَلُكَ عِلْمًا نَافِعًا، وَرِزْقًا طَيِّبًا، وَعَمَلًا مُتَقَبَّلًا", urdu = "اے اللہ! میں تجھ سے نفع بخش علم، پاکیزہ رزق اور قبول ہونے والے عمل کا سوال کرتا ہوں۔" },
    { title = "4. Evening Azkar (1)", arabic = "أَمْسَيْنَا وَأَمْسَى الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ، لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ", urdu = "ہم نے شام کی اور اللہ کے ملک نے بھی شام کی، اور تمام تعریفیں اللہ ہی کے لیے ہیں، اللہ کے سوا کوئی معبود نہیں وہ اکیلا ہے اس کا کوئی شریک نہیں۔" },
    { title = "5. Evening Azkar (Protection)", arabic = "أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ شَرِّ مَا خَلَقَ", urdu = "میں اللہ کے کامل کلمات کی پناہ مانگتا ہوں ہر اس چیز کے شر سے جو اس نے پیدا کی۔" },
    { title = "6. Before Sleeping", arabic = "اللَّهُمَّ بِاسْمِكَ أَمُوتُ وَأَحْيَا", urdu = "اے اللہ! میں تیرے ہی نام کے ساتھ مرتا (سوتا) ہوں اور تیرے ہی نام کے ساتھ زندہ ہوتا (جاگتا) ہوں۔" },
    { title = "7. Dusting Bed Before Sleep", arabic = "بِاسْمِكَ رَبِّ وَضَعْتُ جَنْبِي، وَبِكَ أَرْفَعُهُ", urdu = "اے میرے رب! تیرے نام سے میں نے اپنا پہلو رکھا اور تیرے ہی نام سے اسے اٹھاؤں گا۔" },
    { title = "8. Fear or Restlessness During Sleep", arabic = "أَعُوذُ بِكَلِمَاتِ اللَّهِ التَّامَّاتِ مِنْ غَضَبِهِ وَعِقَابِهِ وَشَرِّ عِبَادِهِ", urdu = "میں اللہ کے پورے کلمات کی پناہ مانگتا ہوں اس کے غصے، اس کے عذاب اور اس کے بندوں کے شر سے۔" },
    { title = "9. Upon Waking Up", arabic = "الْحَمْدُ لِلَّهِ الَّذِي أَحْيَانَا بَعْدَ مَا أَمَاتَنَا وَإِلَيْهِ النُّشُورُ", urdu = "تمام تعریفیں اس اللہ کے لیے ہیں جس نے ہمیں سلانے کے بعد زندہ کیا اور اسی کی طرف اٹھ کر جانا ہے۔" },
    { title = "10. Waking Up at Night", arabic = "لَا إِلَهَ إِلَّا اللَّهُ الْوَاحِدُ الْقَهَّارُ، رَبُّ السَّمَاوَاتِ وَالْأَرْضِ وَمَا بَيْنَهُمَا الْعَزِيزُ الْغَفَّارُ", urdu = "اللہ کے سوا کوئی معبود نہیں جو یکتا اور سب پر غالب ہے، آسمانوں اور زمین اور ان کے درمیان کی ہر چیز کا رب ہے، عزت والا اور بڑا بخشنے والا ہے۔" },
    { title = "11. Entering the Washroom", arabic = "اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنَ الْخُبُثِ وَالْخَبَائِثِ", urdu = "اے اللہ! میں ناپاک جنوں اور ناپاک جنیوں (خبیث مرد اور عورت شیطانوں) سے تیری پناہ مانگتا ہوں۔" },
    { title = "12. Leaving the Washroom", arabic = "غُفْرَانَكَ", urdu = "اے اللہ! میں تیری بخشش چاہتا ہوں۔" },
    { title = "13. Starting Wuzu (Ablution)", arabic = "بِسْمِ اللَّهِ الْعَظِيمِ وَالْحَمْدُ لِلَّهِ عَلَى دِينِ الْإِسْلَامِ", urdu = "عظمت والے اللہ کے نام سے شروع کرتا ہوں اور دینِ اسلام پر اللہ کا شکر ادا کرتا ہوں۔" },
    { title = "14. After Completing Wuzu", arabic = "أَشْهَدُ أَنْ لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ وَأَشْهَدُ أَنَّ مُحَمَّدًا عَبْدُهُ وَرَسُولُهُ", urdu = "میں گواہی دیتا ہوں کہ اللہ کے سوا کوئی معبود نہیں وہ اکیلا ہے اس کا کوئی شریک نہیں اور گواہی دیتا ہوں کہ محمد اس کے بندے اور رسول ہیں۔" },
    { title = "15. Leaving the House", arabic = "بِسْمِ اللَّهِ، تَوَكَّلْتُ عَلَى اللَّهِ، وَلَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ", urdu = "اللہ کے نام سے، میں نے اللہ پر بھروسہ کیا، اور گناہوں سے بچنے کی طاقت اور نیکی کرنے کی قوت صرف اللہ ہی کی مدد سے ہے۔" },
    { title = "16. Entering the House", arabic = "اللَّهُمَّ إِنِّي أَسْأَلُكَ خَيْرَ الْمَوْلَجِ وَخَيْرَ الْمَخْرَجِ، بِسْمِ اللَّهِ وَلَجْنَا، وَبِسْمِ اللَّهِ خَرَجْنَا", urdu = "اے اللہ! میں تجھ سے داخل ہونے اور نکلنے کی بھلائی مانگتا ہوں، اللہ کے نام سے ہم داخل ہوئے اور اللہ کے نام سے نکلے۔" },
    { title = "17. Going to the Masjid", arabic = "اللَّهُمَّ اجْعَلْ فِي قَلْبِي نُورًا، وَفِي لِسَانِي نُورًا، وَاجْعَلْ فِي سَمْعِي نُورًا، وَاجْعَلْ فِي بَصَرِي نُورًا", urdu = "اے اللہ! میرے دل میں نور پیدا فرما، میری زبان میں نور پیدا فرما، میرے کانوں میں نور اور میری آنکھوں میں نور پیدا فرما۔" },
    { title = "18. Entering the Masjid", arabic = "اللَّهُمَّ افْتَحْ لِي أَبْوَابَ رَحْمَتِكَ", urdu = "اے اللہ! میرے لیے اپنی رحمت کے دروازے کھول دے۔" },
    { title = "19. Leaving the Masjid", arabic = "اللَّهُمَّ إِنِّي أَسْأَلُكَ مِنْ فَضْلِكَ", urdu = "اے اللہ! میں تجھ سے تیرا فضل مانگتا ہوں۔" },
    { title = "20. After Hearing Azan", arabic = "اللَّهُمَّ رَبَّ هَذِهِ الدَّعْوَةِ التَّامَّةِ وَالصَّلَاةِ الْقَائِمَةِ، آتِ مُحَمَّدًا الْوَسِيلَةَ وَالْفَضِيلَةَ", urdu = "اے اللہ! اس کامل پکار اور قائم ہونے والی نماز کے رب، حضرت محمد ﷺ کو وسیلہ اور فضیلت عطا فرما۔" },
    { title = "21. Sana (Opening Supplication in Salah)", arabic = "سُبْحَانَكَ اللَّهُمَّ وَبِحَمْدِكَ، وَتَبَارَكَ اسْمُكَ، وَتَعَالَى جَدُّكَ، وَلَا إِلَهَ غَيْرُكَ", urdu = "اے اللہ! تو پاک ہے اور تیری ہی تعریف ہے، تیرا نام بابرکت ہے، تیری شان بلند ہے اور تیرے سوا کوئی معبود نہیں۔" },
    { title = "22. Tasbeeh in Ruku", arabic = "سُبْحَانَ رَبِّيَ الْعَظِيمِ", urdu = "پاک ہے میرا رب جو بڑی عظمت والا ہے۔" },
    { title = "23. Rising from Ruku", arabic = "سَمِعَ اللَّهُ لِمَنْ حَمِدَهُ، رَبَّنَا وَلَكَ الْحَمْدُ", urdu = "اللہ نے سن لیا اس شخص کی بات جس نے اس کی تعریف کی، اے ہمارے رب! تیرے ہی لیے تمام تعریفیں ہیں۔" },
    { title = "24. Tasbeeh in Sajdah", arabic = "سُبْحَانَ رَبِّيَ الْأَعْلَى", urdu = "پاک ہے میرا رب جو سب سے بلند ہے۔" },
    { title = "25. Sitting Between Two Sajdahs", arabic = "رَبِّ اغْفِرْ لِي، رَبِّ اغْفِرْ لِي", urdu = "اے میرے رب! مجھے بخش دے، اے میرے رب! مجھے بخش دے۔" },
    { title = "26. Tashahhud (At-Tahiyyat)", arabic = "التَّحِيَّاتُ لِلَّهِ وَالصَّلَوَاتُ وَالطَّيِّبَاتُ، السَّلَامُ عَلَيْكَ أَيُّهَا النَّبِيُّ وَرَحْمَةُ اللَّهِ وَبَرَكَاتُهُ", urdu = "تمام قولی عبادتیں، بدنی عبادتیں اور مالی عبادتیں اللہ کے لیے ہیں، اے نبی! آپ پر سلام ہو اور اللہ کی رحمت اور اس کی برکتیں ہوں۔" },
    { title = "27. Durood-e-Ibrahim", arabic = "اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ وَعَلَى آلِ مُحَمَّدٍ كَمَا صَلَّيْتَ عَلَى إِبْرَاهِيمَ وَعَلَى آلِ إِبْرَاهِيمَ إِنَّكَ حَمِيدٌ مَجِيدٌ", urdu = "اے اللہ! محمد ﷺ اور ان کی آل پر رحمت نازل فرما جیسے تو نے ابراہیم اور ان کی آل پر رحمت نازل فرمائی، بے شک تو بڑی تعریف والا اور بزرگی والا ہے۔" },
    { title = "28. Seeking Refuge After Tashahhud", arabic = "اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنْ عَذَابِ جَهَنَّمَ، وَمِنْ عَذَابِ الْقَبْرِ، وَمِنْ فِتْنَةِ الْمَحْيَا وَالْمَمَاتِ", urdu = "اے اللہ! میں جہنم کے عذاب سے، قبر کے عذاب سے، اور زندگی و موت کی آزمائشوں سے تیری پناہ مانگتا ہوں۔" },
    { title = "29. After Salam in Salah", arabic = "أَسْتَغْفِرُ اللَّهَ، اللَّهُمَّ أَنْتَ السَّلَامُ وَمِنْكَ السَّلَامُ، تَبَارَكْتَ يَا ذَا الْجَلَالِ وَالْإِكْرَامِ", urdu = "میں اللہ سے مغفرت چاہتا ہوں، اے اللہ! تو سلامتی والا ہے اور تیری ہی طرف سے سلامتی ہے، تو بابرکت ہے اے جلال اور بزرگی والے۔" },
    { title = "30. Dua-e-Istikhara", arabic = "اللَّهُمَّ إِنِّي أَسْتَخِيرُكَ بِعِلْمِكَ، وَأَسْتَقْدِرُكَ بِقُدْرَتِكَ، وَأَسْأَلُكَ مِنْ فَضْلِكَ الْعَظِيمِ", urdu = "اے اللہ! میں تیرے علم کے ذریعے تجھ سے خیر طلب کرتا ہوں اور تیری قدرت کے ذریعے تجھ سے طاقت مانگتا ہوں اور تیرے عظیم فضل کا سوال کرتا ہوں۔" },
    { title = "31. Before Eating", arabic = "بِسْمِ اللَّهِ وَعَلَى بَرَكَةِ اللَّهِ", urdu = "اللہ کے نام سے اور اللہ کی برکت پر (کھانا شروع کرتا ہوں)۔" },
    { title = "32. If Forgot Bismillah Before Eating", arabic = "بِسْمِ اللَّهِ فِي أَوَّلِهِ وَآخِرِهِ", urdu = "اللہ کے نام سے اس کے شروع میں بھی اور اس کے آخر میں بھی۔" },
    { title = "33. After Finishing Meal", arabic = "الْحَمْدُ لِلَّهِ الَّذِي أَطْعَمَنَا وَسَقَانَا وَجَعَلَنَا مُسْلِمِينَ", urdu = "تمام تعریفیں اس اللہ کے لیے ہیں جس نے ہمیں کھلایا، پلایا اور ہمیں مسلمان بنایا۔" },
    { title = "34. After Drinking Milk", arabic = "اللَّهُمَّ بَارِكْ لَنَا فِيهِ وَزِدْنَا مِنْهُ", urdu = "اے اللہ! ہمارے لیے اس (دودھ) میں برکت عطا فرما اور ہمیں اس سے زیادہ عطا فرما۔" },
    { title = "35. Dua for the Host", arabic = "اللَّهُمَّ بَارِكْ لَهُمْ فِيمَا رَزَقْتَهُمْ، وَاغْفِرْ لَهُمْ وَارْحَمْهُمْ", urdu = "اے اللہ! تو نے انہیں جو رزق دیا ہے اس میں برکت عطا فرما، انہیں بخش دے اور ان پر رحم فرما۔" },
    { title = "36. Wearing New Clothes", arabic = "الْحَمْدُ لِلَّهِ الَّذِي كَسَانِي هَذَا وَرَزَقَنِيهِ مِنْ غَيْرِ حَوْلٍ مِنِّي وَلَا قُوَّةٍ", urdu = "تمام تعریفیں اس اللہ کے لیے ہیں جس نے مجھے یہ لباس پہنایا اور میری کسی طاقت و قوت کے بغیر مجھے یہ عطا فرمایا۔" },
    { title = "37. Taking Off Clothes", arabic = "بِسْمِ اللَّهِ الَّذِي لَا إِلَهَ إِلَّا هُوَ", urdu = "اس اللہ کے نام سے جس کے سوا کوئی معبود نہیں۔" },
    { title = "38. Boarding a Vehicle", arabic = "سُبْحَانَ الَّذِي سَخَّرَ لَنَا هَذَا وَمَا كُنَّا لَهُ مُقْرِنِينَ وَإِنَّا إِلَى رَبِّنَا لَمُنْقَلِبُونَ", urdu = "پاک ہے وہ ذات جس نے اس سواری کو ہمارے تابع کر دیا حالانکہ ہم اسے قابو کرنے والے نہ تھے، اور بے شک ہمیں اپنے رب کی طرف لوٹ کر جانا ہے۔" },
    { title = "39. Dua for Travel (Safar)", arabic = "اللَّهُمَّ إِنَّا نَسْأَلُكَ فِي سَفَرِنَا هَذَا الْبِرَّ وَالتَّقْوَى، وَمِنَ الْعَمَلِ مَا تَرْضَى", urdu = "اے اللہ! ہم اپنے اس سفر میں تجھ سے نیکی اور پرہیزگاری کا سوال کرتے ہیں اور ایسے عمل کا جس سے تو راضی ہو جائے۔" },
    { title = "40. Returning from Travel", arabic = "آيِبُونَ، تَائِبُونَ، عَابِدُونَ، لِرَبِّنَا حَامِدُونَ", urdu = "ہم لوٹنے والے، توبہ کرنے والے، عبادت کرنے والے اور اپنے رب کی حمد بیان کرنے والے ہیں۔" },
    { title = "41. Entering the Market", arabic = "لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ، يُحْيِي وَيُمِيتُ", urdu = "اللہ کے سوا کوئی معبود نہیں وہ اکیلا ہے اس کا کوئی شریک نہیں، اسی کے لیے بادشاہی اور اسی کے لیے تعریف ہے، وہی زندہ کرتا اور مارتا ہے۔" },
    { title = "42. Upon Sneezing", arabic = "الْحَمْدُ لِلَّهِ رَبِّ الْعَالَمِينَ", urdu = "تمام تعریفیں اللہ کے لیے ہیں جو تمام جہانوں کا رب ہے۔" },
    { title = "43. Reply to Someone Sneezing", arabic = "يَرْحَمُكَ اللَّهُ", urdu = "اللہ تجھ پر رحم فرمائے۔" },
    { title = "44. Greeting a Muslim", arabic = "السَّلَامُ عَلَيْكُمْ وَرَحْمَةُ اللَّهِ وَبَرَكَاتُهُ", urdu = "آپ پر سلامتی ہو اور اللہ کی رحمت اور اس کی برکتیں ہوں۔" },
    { title = "45. Relief from Anxiety and Sorrow", arabic = "اللَّهُمَّ إِنِّي أَعُوذُ بِكَ مِنَ الْهَمِّ وَالْحَزَنِ، وَالْعَجْزِ وَالْكَسَلِ، وَالْبُخْلِ وَالْجُبْنِ", urdu = "اے اللہ! میں فکر اور غم سے، عاجزی اور سستی سے، اور بخل اور بزدلی سے تیری پناہ مانگتا ہوں۔" },
    { title = "46. At Time of Calamity or Loss", arabic = "إِنَّا لِلَّهِ وَإِنَّا إِلَيْهِ رَاجِعُونَ، اللَّهُمَّ أْجُرْنِي فِي مُصِيبَتِي وَأَخْلِفْ لِي خَيْرًا مِنْهَا", urdu = "بے شک ہم اللہ کے ہیں اور اسی کی طرف لوٹ کر جانے والے ہیں، اے اللہ! مجھے میری مصیبت کا اجر دے اور اس کے بدلے مجھے اس سے بہتر عطا فرما۔" },
    { title = "47. Protection from Fear or Enemies", arabic = "اللَّهُمَّ إِنَّا نَجْعَلُكَ فِي نُحُورِهِمْ وَنَعُوذُ بِكَ مِنْ شُرُورِهِمْ", urdu = "اے اللہ! ہم تجھے ان کے مقابلے میں کرتے ہیں اور ان کے شر سے تیری پناہ مانگتے ہیں۔" },
    { title = "48. Freedom from Debt", arabic = "اللَّهُمَّ اكْفِنِي بِحَلَالِكَ عَنْ حَرَامِكَ، وَأَغْنِنِي بِفَضْلِكَ عَمَّنْ سِوَاكَ", urdu = "اے اللہ! اپنے حلال رزق کے ذریعے مجھے حرام سے بچا لے اور اپنے فضل سے مجھے غیروں سے بے نیاز کر دے۔" },
    { title = "49. When It Rains", arabic = "اللَّهُمَّ صَيِّبًا نَافِعًا", urdu = "اے اللہ! اسے نفع بخش بارش بنا دے۔" },
    { title = "50. After Rainfall", arabic = "مُطِرْنَا بِفَضْلِ اللَّهِ وَرَحْمَتِهِ", urdu = "ہم پر اللہ کے فضل اور اس کی رحمت سے بارش برسائی گئی۔" },
    { title = "51. Sighting the New Moon", arabic = "اللَّهُمَّ أَهِلَّهُ عَلَيْنَا بِالْيُمْنِ وَالْإِيمَانِ، وَالسَّلَامَةِ وَالْإِسْلَامِ", urdu = "اے اللہ! اس چاند کو ہم پر برکت اور ایمان، سلامتی اور اسلام کے ساتھ طلوع فرما۔" },
    { title = "52. At the Time of Iftar", arabic = "اللَّهُمَّ إِنِّي لَكَ صُمْتُ وَبِكَ آمَنْتُ وَعَلَيْكَ تَوَكَّلْتُ وَعَلَى رِزْقِكَ أَفْطَرْتُ", urdu = "اے اللہ! میں نے تیرے لیے روزہ رکھا اور تجھ پر ایمان لایا اور تجھ پر بھروسہ کیا اور تیرے رزق سے افطار کیا۔" },
    { title = "53. Dua for Laylat-ul-Qadr", arabic = "اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي", urdu = "اے اللہ! بے شک تو معاف کرنے والا ہے، معاف کرنے کو پسند فرماتا ہے، پس مجھے معاف فرما دے۔" },
    { title = "54. Visiting the Sick", arabic = "اللَّهُمَّ رَبَّ النَّاسِ أَذْهِبِ الْبَأْسَ، اشْفِ أَنْتَ الشَّافِي، لَا شِفَاءَ إِلَّا شِفَاؤُكَ", urdu = "اے لوگوں کے رب! تکلیف دور فرما، شفا عطا فرما، تو ہی شفا دینے والا ہے، تیری شفا کے سوا کوئی شفا نہیں۔" },
    { title = "55. Funeral Prayer (Salat-ul-Janazah)", arabic = "اللَّهُمَّ اغْفِرْ لِحَيِّنَا وَمَيِّتِنَا، وَشَاهِدِنَا وَغَائِبِنَا، وَصَغِيرِنَا وَكَبِيرِنَا", urdu = "اے اللہ! ہمارے زندوں اور مردوں کو، حاضر اور غائب کو، اور چھوٹوں اور بڑوں کو بخش دے۔" },
    { title = "56. Visiting the Graveyard", arabic = "السَّلَامُ عَلَيْكُمْ أَهْلَ الدِّيَارِ مِنَ الْمُؤْمِنِينَ وَالْمُسْلِمِينَ، وَإِنَّا إِنْ شَاءَ اللَّهُ بِكُمْ لَاحِقُونَ", urdu = "اے مومن اور مسلمان قبر والوں! تم پر سلامتی ہو، اور اللہ نے چاہا تو ہم بھی تم سے ملنے والے ہیں۔" },
    { title = "57. Istighfar (Seeking Forgiveness)", arabic = "أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ الَّذِي لَا إِلَهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ وَأَتُوبُ إِلَيْهِ", urdu = "میں اللہ عظیم سے بخشش مانگتا ہوں جس کے سوا کوئی معبود نہیں، جو زندہ اور سب کا تھامنے والا ہے، اور اسی کی طرف توبہ کرتا ہوں۔" },
    { title = "58. Asking for Jannah & Refuge from Hell", arabic = "اللَّهُمَّ إِنِّي أَسْأَلُكَ الْجَنَّةَ، وَأَعُوذُ بِكَ مِنَ النَّارِ", urdu = "اے اللہ! میں تجھ سے جنت کا سوال کرتا ہوں اور جہنم کی آگ سے تیری پناہ مانگتا ہوں۔" },
    { title = "59. Dua for Parents and Believers", arabic = "رَبَّنَا اغْفِرْ لِي وَلِوَالِدَيَّ وَلِلْمُؤْمِنِينَ يَوْمَ يَقُومُ الْحِسَابُ", urdu = "اے ہمارے رب! مجھے، میرے والدین کو اور تمام مومنوں کو اس دن بخش دے جس دن حساب قائم ہوگا۔" },
    { title = "60. Comprehensive Dua (Rabbana Atina)", arabic = "رَبَّنَا آتِنَا فِي الدُّنْيَا حَسَنَةً وَفِي الْآخِرَةِ حَسَنَةً وَقِنَا عَذَابَ النَّارِ", urdu = "اے ہمارے رب! ہمیں دنیا میں بھی بھلائی عطا فرما اور آخرت میں بھی بھلائی عطا فرما اور ہمیں آگ کے عذاب سے بچا۔" }
}

local ASMA_UL_HUSNA = {
    { num = 1, ar = "الرَّحْمَنُ", en = "Ar-Rahman", ur = "بے حد رحم کرنے والا" },
    { num = 2, ar = "الرَّحِيمُ", en = "Ar-Raheem", ur = "نہایت مہربان" },
    { num = 3, ar = "الْمَلِكُ", en = "Al-Malik", ur = "حقیقی بادشاہ" },
    { num = 4, ar = "الْقُدُّوسُ", en = "Al-Quddus", ur = "نہایت پاک ذات" },
    { num = 5, ar = "السَّلَامُ", en = "As-Salam", ur = "سلامتی دینے والا" },
    { num = 6, ar = "الْمُؤْمِنُ", en = "Al-Mu'min", ur = "امن و امان دینے والا" },
    { num = 7, ar = "الْمُهَيْمِنُ", en = "Al-Muhaymin", ur = "نگہبان اور محافظ" },
    { num = 8, ar = "الْعَزِيزُ", en = "Al-Aziz", ur = "سب پر غالب، عزت والا" },
    { num = 9, ar = "الْجَبَّارُ", en = "Al-Jabbar", ur = "زبردست، بگڑے کام بنانے والا" },
    { num = 10, ar = "الْمُتَكَبِّرُ", en = "Al-Mutakabbir", ur = "بڑائی اور عظمت والا" },
    { num = 11, ar = "الْخَالِقُ", en = "Al-Khaliq", ur = "پیدا کرنے والا" },
    { num = 12, ar = "الْبَارِئُ", en = "Al-Bari", ur = "جان ڈالنے والا، وجود بخشنے والا" },
    { num = 13, ar = "الْمُصَوِّرُ", en = "Al-Musawwir", ur = "صورتیں بنانے والا" },
    { num = 14, ar = "الْغَفَّارُ", en = "Al-Ghaffar", ur = "بڑا بخشنے والا" },
    { num = 15, ar = "الْقَهَّارُ", en = "Al-Qahhar", ur = "سب کو قابو میں رکھنے والا" },
    { num = 16, ar = "الْوَهَّابُ", en = "Al-Wahhab", ur = "بے غرض عطا کرنے والا" },
    { num = 17, ar = "الرَّزَّاقُ", en = "Ar-Razzaq", ur = "رزق دینے والا" },
    { num = 18, ar = "الْفَتَّاحُ", en = "Al-Fattah", ur = "مشکلیں کھولنے والا" },
    { num = 19, ar = "اَلْعَلِيْمُ", en = "Al-Alim", ur = "سب کچھ جاننے والا" },
    { num = 20, ar = "الْقَابِضُ", en = "Al-Qabid", ur = "رزق تنگ کرنے والا" },
    { num = 21, ar = "الْبَاسِطُ", en = "Al-Basit", ur = "رزق کشادہ کرنے والا" },
    { num = 22, ar = "الْخَافِضُ", en = "Al-Khafid", ur = "پست کرنے والا" },
    { num = 23, ar = "الرَّافِعُ", en = "Ar-Rafi", ur = "بلند کرنے والا" },
    { num = 24, ar = "الْمُعِزُّ", en = "Al-Mu'izz", ur = "عزت دینے والا" },
    { num = 25, ar = "المُذِلُّ", en = "Al-Mudhill", ur = "ذلت دینے والا" },
    { num = 26, ar = "السَّمِيعُ", en = "As-Sami", ur = "سب کچھ سننے والا" },
    { num = 27, ar = "الْبَصِيرُ", en = "Al-Basir", ur = "سب کچھ دیکھنے والا" },
    { num = 28, ar = "الْحَكَمُ", en = "Al-Hakam", ur = "حاکمِ حقیقی" },
    { num = 29, ar = "الْعَدْلُ", en = "Al-Adl", ur = "سراپا انصاف کرنے والا" },
    { num = 30, ar = "اللَّطِيفُ", en = "Al-Latif", ur = "نہایت باریک بین اور مہربان" },
    { num = 31, ar = "الْخَبِيرُ", en = "Al-Khabir", ur = "ہر بات سے باخبر" },
    { num = 32, ar = "الْحَلِيمُ", en = "Al-Halim", ur = "نہایت بردبار" },
    { num = 33, ar = "الْعَظِيمُ", en = "Al-Azim", ur = "بہت عظمت والا" },
    { num = 34, ar = "الْغَفُورُ", en = "Al-Ghafur", ur = "بہت معاف فرمانے والا" },
    { num = 35, ar = "الشَّكُورُ", en = "Ash-Shakur", ur = "قدردان" },
    { num = 36, ar = "الْعَلِيُّ", en = "Al-Ali", ur = "بہت بلند و بالا" },
    { num = 37, ar = "الْكَبِيرُ", en = "Al-Kabir", ur = "بہت بڑا" },
    { num = 38, ar = "الْحَفِيظُ", en = "Al-Hafiz", ur = "سب کا محافظ" },
    { num = 39, ar = "المُقيِت", en = "Al-Muqit", ur = "روزی پہنچانے والا" },
    { num = 40, ar = "الْحسِيبُ", en = "Al-Hasib", ur = "حساب لینے والا" },
    { num = 41, ar = "الْجَلِيلُ", en = "Al-Jalil", ur = "بڑے جلال والا" },
    { num = 42, ar = "الْكَرِيمُ", en = "Al-Karim", ur = "بڑا کرم کرنے والا" },
    { num = 43, ar = "الرَّقِيبُ", en = "Ar-Raqib", ur = "نگہبانی کرنے والا" },
    { num = 44, ar = "الْمُجِيبُ", en = "Al-Mujib", ur = "دعائیں قبول کرنے والا" },
    { num = 45, ar = "الْوَاسِعُ", en = "Al-Wasi", ur = "بڑی وسعت والا" },
    { num = 46, ar = "الْحَكِيمُ", en = "Al-Hakim", ur = "بڑی حکمت والا" },
    { num = 47, ar = "الْوَدُودُ", en = "Al-Wadud", ur = "بہت محبت کرنے والا" },
    { num = 48, ar = "الْمَجِيدُ", en = "Al-Majid", ur = "بڑی شان والا" },
    { num = 49, ar = "الْبَاعِثُ", en = "Al-Ba'ith", ur = "مردوں کو زندہ کرنے والا" },
    { num = 50, ar = "الشَّهِيدُ", en = "Ash-Shahid", ur = "ہر جگہ حاضر و گواہ" },
    { num = 51, ar = "الْحَقُّ", en = "Al-Haqq", ur = "سچا اور برحق" },
    { num = 52, ar = "الْوَكِيلُ", en = "Al-Wakil", ur = "سب کا کارساز" },
    { num = 53, ar = "الْقَوِيُّ", en = "Al-Qawiyy", ur = "بڑی طاقت والا" },
    { num = 54, ar = "الْمَتِينُ", en = "Al-Matin", ur = "نہایت مضبوط" },
    { num = 55, ar = "الْوَلِيُّ", en = "Al-Waliyy", ur = "مددگار اور دوست" },
    { num = 56, ar = "الْحَمِيدُ", en = "Al-Hamid", ur = "تمام تعریفوں کے لائق" },
    { num = 57, ar = "الْمُحْصِي", en = "Al-Muhsi", ur = "ہر چیز کو شمار میں رکھنے والا" },
    { num = 58, ar = "الْمُبْدِئُ", en = "Al-Mubdi", ur = "پہلی بار پیدا کرنے والا" },
    { num = 59, ar = "الْمُعِيدُ", en = "Al-Mu'id", ur = "دوبارہ پیدا کرنے والا" },
    { num = 60, ar = "الْمُحْيِي", en = "Al-Muhyi", ur = "زندگی دینے والا" },
    { num = 61, ar = "اَلْمُمِيتُ", en = "Al-Mumit", ur = "موت دینے والا" },
    { num = 62, ar = "الْحَيُّ", en = "Al-Hayy", ur = "ہمیشہ زندہ رہنے والا" },
    { num = 63, ar = "الْقَيُّومُ", en = "Al-Qayyum", ur = "سب کو قائم رکھنے والا" },
    { num = 64, ar = "الْوَاجِدُ", en = "Al-Wajid", ur = "ہر چیز پانے والا" },
    { num = 65, ar = "الْمَاجِدُ", en = "Al-Majid", ur = "بزرگی والا" },
    { num = 66, ar = "الْواحِدُ", en = "Al-Wahid", ur = "اکیلا اور یکتا" },
    { num = 67, ar = "اَلاَحَدُ", en = "Al-Ahad", ur = "بے مثال ایک" },
    { num = 68, ar = "الصَّمَدُ", en = "As-Samad", ur = "بے نیاز" },
    { num = 69, ar = "الْقَادِرُ", en = "Al-Qadir", ur = "پوری قدرت والا" },
    { num = 70, ar = "الْمُقْتَدِرُ", en = "Al-Muqtadir", ur = "کامل اختیار والا" },
    { num = 71, ar = "الْمُقَدِّمُ", en = "Al-Muqaddim", ur = "آگے بڑھانے والا" },
    { num = 72, ar = "الْمُؤَخِّرُ", en = "Al-Mu'akhkhir", ur = "پیچھے کرنے والا" },
    { num = 73, ar = "الأوَّلُ", en = "Al-Awwal", ur = "سب سے پہلے" },
    { num = 74, ar = "الآخِرُ", en = "Al-Akhir", ur = "سب کے بعد" },
    { num = 75, ar = "الظَّاهِرُ", en = "Az-Zahir", ur = "بالکل ظاہر" },
    { num = 76, ar = "الْبَاطِنُ", en = "Al-Batin", ur = "پوشیدہ، باطن کو جاننے والا" },
    { num = 77, ar = "الْوَالِي", en = "Al-Wali", ur = "مالک و متصرف" },
    { num = 78, ar = "الْمُتَعَالِي", en = "Al-Muta'ali", ur = "سب سے بلند تر" },
    { num = 79, ar = "الْبَرُّ", en = "Al-Barr", ur = "احسان کرنے والا" },
    { num = 80, ar = "التَّوَابُ", en = "At-Tawwab", ur = "توبہ قبول کرنے والا" },
    { num = 81, ar = "الْمُنْتَقِمُ", en = "Al-Muntaqim", ur = "بدلہ لینے والا" },
    { num = 82, ar = "العَفُوُّ", en = "Al-Afuww", ur = "درگزر کرنے والا" },
    { num = 83, ar = "الرَّؤُوفُ", en = "Ar-Ra'uf", ur = "نہایت شفیق" },
    { num = 84, ar = "مَالِكُ الْمُلْكِ", en = "Malik-ul-Mulk", ur = "تمام کائنات کا مالک" },
    { num = 85, ar = "ذُو الْجَلَالِ وَالْإِكْرَامِ", en = "Dhul-Jalali wal-Ikram", ur = "جلال اور انعام و اکرام والا" },
    { num = 86, ar = "الْمُقْسِطُ", en = "Al-Muqsit", ur = "عدل قائم کرنے والا" },
    { num = 87, ar = "الْجَامِعُ", en = "Al-Jami", ur = "سب کو جمع کرنے والا" },
    { num = 88, ar = "الْغَنِيُّ", en = "Al-Ghani", ur = "بے پرواہ اور غنی" },
    { num = 89, ar = "الْمُغْنِي", en = "Al-Mughni", ur = "غنی کرنے والا" },
    { num = 90, ar = "اَلْمَانِعُ", en = "Al-Mani", ur = "روکنے والا" },
    { num = 91, ar = "الضَّارَّ", en = "Ad-Darr", ur = "نقصان پہنچانے کا مالک" },
    { num = 92, ar = "النَّافِعُ", en = "An-Nafi", ur = "نفع پہنچانے والا" },
    { num = 93, ar = "النُّورُ", en = "An-Nur", ur = "روشن کرنے والا" },
    { num = 94, ar = "الْهَادِي", en = "Al-Hadi", ur = "ہدایت دینے والا" },
    { num = 95, ar = "الْبَدِيعُ", en = "Al-Badi", ur = "بے مثال پیدا کرنے والا" },
    { num = 96, ar = "الْبَاقِي", en = "Al-Baqi", ur = "ہمیشہ باقی رہنے والا" },
    { num = 97, ar = "الْوَارِثُ", en = "Al-Warith", ur = "سب کا وارث" },
    { num = 98, ar = "الرَّشِيدُ", en = "Ar-Rashid", ur = "سیدھی راہ دکھانے والا" },
    { num = 99, ar = "الصَّبُورُ", en = "As-Sabur", ur = "بڑا صبر کرنے والا" }
}

local TASBEEH_PRESETS = {
    "1. SubhanAllah (سُبْحَانَ اللَّهِ)",
    "2. Alhamdulillah (الْحَمْدُ لِلَّهِ)",
    "3. Allahu Akbar (اللَّهُ أَكْبَرُ)",
    "4. Astaghfirullah (أَسْتَغْفِرُ اللَّهَ)",
    "5. La ilaha illallah (لَا إِلَهَ إِلَّا اللَّهُ)",
    "6. Durood Sharif (اللَّهُمَّ صَلِّ عَلَى مُحَمَّدٍ)"
}

local function getSelectedTranslator()
    local idx = prefs.getInt("saved_urdu_idx", 1)
    return URDU_TRANSLATORS[idx] or URDU_TRANSLATORS[1]
end

local function getSelectedTafseer()
    local idx = prefs.getInt("saved_tafseer_idx", 1)
    return URDU_TAFASEER[idx] or URDU_TAFASEER[1]
end

local function getTheme()
    local dark = prefs.getBoolean("dark_mode", false)
    if dark then
        return {
            bg = Color.parseColor("#121212"),
            card = Color.parseColor("#1E1E1E"),
            text = Color.parseColor("#F5F5F5"),
            subText = Color.parseColor("#B0BEC5"),
            accent = Color.parseColor("#4CAF50"),
            header = Color.parseColor("#0D3B2E")
        }
    else
        return {
            bg = Color.parseColor("#FFFFFF"),
            card = Color.parseColor("#F4F6F5"),
            text = Color.parseColor("#111111"),
            subText = Color.parseColor("#37474F"),
            accent = Color.parseColor("#1B4D3E"),
            header = Color.parseColor("#1B4D3E")
        }
    end
end

local function getFontSize()
    return prefs.getInt("font_size", 20)
end

local function getAudioMode()
    return prefs.getInt("audio_mode", 1)
end

local function notifyUser(txt)
    Toast.makeText(ctx, txt, Toast.LENGTH_SHORT).show()
end

local function stripHtmlTags(rawStr)
    if not rawStr or rawStr == "" then return "" end
    local cleaned = rawStr
    pcall(function()
        if Build.VERSION.SDK_INT >= 24 then
            cleaned = Html.fromHtml(rawStr, Html.FROM_HTML_MODE_LEGACY).toString()
        else
            cleaned = Html.fromHtml(rawStr).toString()
        end
    end)
    cleaned = cleaned:gsub("<[^>]+>", " ")
    cleaned = cleaned:gsub("%s+", " ")
    return cleaned:match("^%s*(.-)%s*$") or cleaned
end

local function copyToClipboard(label, text)
    local ok = pcall(function()
        local cm = ctx.getSystemService(Context.CLIPBOARD_SERVICE)
        local clip = ClipData.newPlainText(label, text)
        cm.setPrimaryClip(clip)
    end)
    if ok then
        notifyUser("Copied to clipboard!")
    else
        notifyUser("Could not copy text")
    end
end

local function shareTextExternal(text)
    pcall(function()
        local intent = Intent(Intent.ACTION_SEND)
        intent.setType("text/plain")
        intent.putExtra(Intent.EXTRA_TEXT, text .. "\n\n— Shared via " .. APP_NAME .. " (" .. APP_VERSION .. ")")
        local chooser = Intent.createChooser(intent, "Share via")
        chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(chooser)
    end)
end

local function openWhatsAppFeedback()
    pcall(function()
        local msg = "Assalam-o-Alaikum " .. DEV_NAME .. ", I am using " .. APP_NAME .. " (" .. APP_VERSION .. ") and would like to share feedback: "
        local encoded = URLEncoder.encode(msg, "UTF-8")
        local url = "https://wa.me/" .. WHATSAPP_NUMBER .. "?text=" .. encoded
        local intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(intent)
    end)
end

local function openTelegramChannel()
    pcall(function()
        local intent = Intent(Intent.ACTION_VIEW, Uri.parse(TELEGRAM_URL))
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ctx.startActivity(intent)
    end)
end

local function formatMillis(ms)
    if not ms or ms < 0 then return "00:00" end
    local totalSec = math.floor(ms / 1000)
    local mins = math.floor(totalSec / 60)
    local secs = totalSec % 60
    return string.format("%02d:%02d", mins, secs)
end

local function stopTimer()
    if timerRunnable ~= nil then
        uiHandler.removeCallbacks(timerRunnable)
        timerRunnable = nil
    end
end

local function releasePreloaded()
    nextReady = false
    nextPreloadedUrl = nil
    if nextPlayer ~= nil then
        pcall(function()
            nextPlayer.release()
        end)
        nextPlayer = nil
    end
end

local function stopAudio()
    playToken = playToken + 1
    stopTimer()
    stopTTS()
    isPrepared = false
    if activePlayer ~= nil then
        pcall(function()
            if activePlayer.isPlaying() then
                activePlayer.stop()
            end
            activePlayer.release()
        end)
        activePlayer = nil
    end
    releasePreloaded()
end

local function applyPlaybackSpeed(player, speedVal)
    if player ~= nil and Build.VERSION.SDK_INT >= 23 then
        pcall(function()
            local params = player.getPlaybackParams()
            params.setSpeed(speedVal)
            player.setPlaybackParams(params)
        end)
    end
end

local function fetchUrlAsync(urlStr, callback)
    luajava.newInstance("java.lang.Thread", luajava.createProxy("java.lang.Runnable", {
        run = function()
            local ok, res = pcall(function()
                local url = URL(urlStr)
                local conn = url.openConnection()
                conn.setRequestMethod("GET")
                conn.setRequestProperty("User-Agent", "Mozilla/5.0")
                conn.setConnectTimeout(12000)
                conn.setReadTimeout(12000)
                local reader = BufferedReader(InputStreamReader(conn.getInputStream(), "UTF-8"))
                local sb = luajava.newInstance("java.lang.StringBuilder")
                local line = reader.readLine()
                while line ~= nil do
                    sb.append(line)
                    line = reader.readLine()
                end
                reader.close()
                return sb.toString()
            end)
            uiHandler.post(luajava.createProxy("java.lang.Runnable", {
                run = function()
                    if ok then
                        callback(true, res)
                    else
                        callback(false, tostring(res))
                    end
                end
            }))
        end
    })).start()
end

-- Auto-Update System (Checks GitHub version.json and updates current script file)
local function getCurrentScriptPath()
    local path = nil
    pcall(function()
        if debug and debug.getinfo then
            local src = debug.getinfo(1, "S").source
            if src and src:sub(1, 1) == "@" then
                path = src:sub(2)
            end
        end
    end)
    return path
end

local function downloadAndInstallUpdate(downloadUrl, newVer)
    notifyUser("Downloading update v" .. tostring(newVer) .. "...")
    fetchUrlAsync(downloadUrl, function(ok, newCode)
        if not ok or not newCode or #newCode < 200 then
            notifyUser("Update download failed. Please check internet connection.")
            return
        end
        local scriptPath = getCurrentScriptPath()
        local saved = false
        if scriptPath ~= nil and scriptPath ~= "" then
            saved = pcall(function()
                local fileObj = File(scriptPath)
                local fos = FileOutputStream(fileObj, false)
                fos.write(luajava.newInstance("java.lang.String", newCode).getBytes("UTF-8"))
                fos.flush()
                fos.close()
            end)
        end
        if saved then
            notifyUser("Updated to v" .. tostring(newVer) .. "! Please reopen the plugin.")
        else
            copyToClipboard("Islamic Hub Pro v" .. tostring(newVer), newCode)
            notifyUser("Update code copied to clipboard! Paste into main.lua.")
        end
    end)
end

local function checkForPluginUpdates(manualTrigger)
    fetchUrlAsync(VERSION_CHECK_URL .. "?t=" .. tostring(os.time()), function(ok, res)
        if not ok then
            if manualTrigger then
                notifyUser("Could not check for updates. Check internet.")
            end
            return
        end
        local parsed, remoteVer, updateUrl, releaseNotes = pcall(function()
            local j = JSONObject(res)
            local v = j.getString("version")
            local u = j.getString("url")
            local n = j.optString("notes", "New features and improvements available.")
            return v, u, n
        end)
        if parsed and remoteVer ~= nil and remoteVer ~= "" and remoteVer ~= CURRENT_VERSION then
            local th = getTheme()
            local upLayout = LinearLayout(ctx)
            upLayout.setOrientation(LinearLayout.VERTICAL)
            upLayout.setPadding(28, 24, 28, 24)
            upLayout.setBackgroundColor(th.bg)

            local msgTv = TextView(ctx)
            msgTv.setText("New Version Available: v" .. remoteVer .. "\nCurrent Version: v" .. CURRENT_VERSION .. "\n\nWhat's New:\n" .. tostring(releaseNotes))
            msgTv.setTextSize(15)
            msgTv.setTextColor(th.text)
            upLayout.addView(msgTv)

            local upDlg = AlertDialog.Builder(ctx)
                .setTitle("Update Available (" .. APP_NAME .. ")")
                .setView(upLayout)
                .create()

            local nowBtn = Button(ctx)
            nowBtn.setText("Update Now")
            nowBtn.setOnClickListener(View.OnClickListener{
                onClick = function(v)
                    upDlg.dismiss()
                    downloadAndInstallUpdate(updateUrl, remoteVer)
                end
            })
            upLayout.addView(nowBtn)

            local laterBtn = Button(ctx)
            laterBtn.setText("Later")
            laterBtn.setOnClickListener(View.OnClickListener{
                onClick = function(v)
                    upDlg.dismiss()
                end
            })
            upLayout.addView(laterBtn)

            pcall(function()
                if upDlg.getWindow() ~= nil then
                    upDlg.getWindow().setType(WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY)
                end
            end)
            upDlg.show()
        elseif manualTrigger then
            notifyUser("You are already using the latest version (" .. APP_VERSION .. ").")
        end
    end)
end

local function buildHeader()
    local th = getTheme()
    local headerBox = LinearLayout(ctx)
    headerBox.setOrientation(LinearLayout.VERTICAL)
    headerBox.setBackgroundColor(th.header)
    headerBox.setPadding(24, 20, 24, 20)

    local titleTv = TextView(ctx)
    titleTv.setText(APP_NAME)
    titleTv.setTextColor(Color.WHITE)
    titleTv.setTextSize(20)
    titleTv.setTypeface(nil, Typeface.BOLD)
    headerBox.addView(titleTv)

    local promoTv = TextView(ctx)
    promoTv.setText("For new updates and CSR plugins, join our Telegram channel in Settings.")
    promoTv.setTextColor(Color.parseColor("#E0E0E0"))
    promoTv.setTextSize(12)
    headerBox.addView(promoTv)

    return headerBox
end

local function createListView(items, onItemClick)
    local th = getTheme()
    local lv = ListView(ctx)
    lv.setBackgroundColor(th.card)
    local adapter = ArrayAdapter(ctx, android.R.layout.simple_list_item_1, items)
    lv.setAdapter(adapter)
    lv.setOnItemClickListener(AdapterView.OnItemClickListener{
        onItemClick = function(parent, view, pos, id)
            onItemClick(pos)
        end
    })
    return lv
end

local function createDropdown(items)
    local sp = Spinner(ctx)
    local adapter = ArrayAdapter(ctx, android.R.layout.simple_spinner_item, items)
    adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
    sp.setAdapter(adapter)
    return sp
end

local function showOverlayDialog(dlg, stopOnDismiss)
    pcall(function()
        if dlg.getWindow() ~= nil then
            dlg.getWindow().setType(WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY)
        end
    end)
    if stopOnDismiss then
        dlg.setOnDismissListener(DialogInterface.OnDismissListener{
            onDismiss = function(d)
                stopAudio()
            end
        })
    end
    dlg.show()
end

local showMainScreen, showQariSelection, showQuranDropdowns, showQuranViewer, showHadithBooksDropdown, showHadithViewer, showDuasViewer, showAsmaUlHusnaViewer, showPrayerTimes, showTasbeeh, showSettings

local SURAH_NAMES = {
    "1. Al-Fatihah (الفاتحة)", "2. Al-Baqarah (البقرة)", "3. Ali 'Imran (آل عمران)", "4. An-Nisa (النساء)",
    "5. Al-Ma'idah (المائدة)", "6. Al-An'am (الأنعام)", "7. Al-A'raf (الأعراف)", "8. Al-Anfal (الأنفال)",
    "9. At-Tawbah (التوبة)", "10. Yunus (يونس)", "11. Hud (هود)", "12. Yusuf (يوسف)",
    "13. Ar-Ra'd (الرعد)", "14. Ibrahim (إبراهيم)", "15. Al-Hijr (الحجر)", "16. An-Nahl (النحل)",
    "17. Al-Isra (الإسراء)", "18. Al-Kahf (الكهف)", "19. Maryam (مريم)", "20. Taha (طه)",
    "21. Al-Anbya (الأنبياء)", "22. Al-Hajj (الحج)", "23. Al-Mu'minun (المؤمنون)", "24. An-Nur (النور)",
    "25. Al-Furqan (الفرقان)", "26. Ash-Shu'ara (الشعراء)", "27. An-Naml (النمل)", "28. Al-Qasas (القصص)",
    "29. Al-'Ankabut (العنكبوت)", "30. Ar-Rum (الروم)", "31. Luqman (لقمان)", "32. As-Sajdah (السجدة)",
    "33. Al-Ahzab (الأحزاب)", "34. Saba (سبأ)", "35. Fatir (فاطر)", "36. Ya-Sin (يس)",
    "37. As-Saffat (الصافات)", "38. Sad (ص)", "39. Az-Zumar (الزمر)", "40. Ghafir (غافر)",
    "41. Fussilat (فصلت)", "42. Ash-Shuraa (الشورى)", "43. Az-Zukhruf (الزخرف)", "44. Ad-Dukhan (الدخان)",
    "45. Al-Jathiyah (الجاثية)", "46. Al-Ahqaf (الأحقاف)", "47. Muhammad (محمد)", "48. Al-Fath (الفتح)",
    "49. Al-Hujurat (الحجرات)", "50. Qaf (ق)", "51. Adh-Dhariyat (الذاريات)", "52. At-Tur (الطور)",
    "53. An-Najm (النجم)", "54. Al-Qamar (القمر)", "55. Ar-Rahman (الرحمن)", "56. Al-Waqi'ah (الواقعة)",
    "57. Al-Hadid (الحديد)", "58. Al-Mujadila (المجادلة)", "59. Al-Hashr (الحشر)", "60. Al-Mumtahanah (الممتحنة)",
    "61. As-Saf (الصف)", "62. Al-Jumu'ah (الجمعة)", "63. Al-Munafiqun (المنافقون)", "64. At-Taghabun (التغابن)",
    "65. At-Talaq (الطلاق)", "66. At-Tahrim (التحريم)", "67. Al-Mulk (الملك)", "68. Al-Qalam (القلم)",
    "69. Al-Haqqah (الحاقة)", "70. Al-Ma'arij (المعارج)", "71. Nuh (نوح)", "72. Al-Jinn (الجن)",
    "73. Al-Muzzammil (المزمل)", "74. Al-Muddaththir (المدثر)", "75. Al-Qiyamah (القيامة)", "76. Al-Insan (الإنسان)",
    "77. Al-Mursalat (المرسلات)", "78. An-Naba (النبأ)", "79. An-Nazi'at (النازعات)", "80. 'Abasa (عبس)",
    "81. At-Takwir (التكوير)", "82. Al-Infitar (الإنفطار)", "83. Al-Mutaffifin (المطففين)", "84. Al-Inshiqaq (الإنشقاق)",
    "85. Al-Buruj (البروج)", "86. At-Tariq (الطارق)", "87. Al-A'la (الأعلى)", "88. Al-Ghashiyah (الغاشية)",
    "89. Al-Fajr (الفجر)", "90. Al-Balad (البلد)", "91. Ash-Shams (الشمس)", "92. Al-Layl (الليل)",
    "93. Ad-Duhaa (الضحى)", "94. Ash-Sharh (الشرح)", "95. At-Tin (التين)", "96. Al-'Alaq (العلق)",
    "97. Al-Qadr (القدر)", "98. Al-Bayyinah (البينة)", "99. Az-Zalzalah (الزلزلة)", "100. Al-'Adiyat (العاديات)",
    "101. Al-Qari'ah (القارعة)", "102. At-Takathur (التكاثر)", "103. Al-'Asr (العصر)", "104. Al-Humazah (الهمزة)",
    "105. Al-Fil (الفيل)", "106. Quraysh (قريش)", "107. Al-Ma'un (الماعون)", "108. Al-Kawthar (الكوثر)",
    "109. Al-Kafirun (الكافرون)", "110. An-Nasr (النصر)", "111. Al-Masad (المسد)", "112. Al-Ikhlas (الإخلاص)",
    "113. Al-Falaq (الفلق)", "114. An-Nas (الناس)"
}

local SURAH_AYAH_COUNTS = {
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
    123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
    112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
    34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
    54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
    60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
    14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
    28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
    29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
    15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
    11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
    5, 4, 5, 6
}

local function saveQuranBookmark(title, kind, numVal, slideIdx)
    prefs.edit()
        .putString("bm_title", title)
        .putString("bm_kind", kind)
        .putInt("bm_num", numVal)
        .putInt("bm_slide", slideIdx or 1)
        .apply()
end

local function saveHadithBookmark(bookIdx, bookName, hNum, slideIdx)
    prefs.edit()
        .putInt("h_bm_book_idx", bookIdx)
        .putString("h_bm_book_name", bookName)
        .putInt("h_bm_num", hNum)
        .putInt("h_bm_slide", slideIdx or 1)
        .apply()
end

-- Text-only Tafseer Popup Dialog (No TTS)
local function showTafseerPopup(surahNum, ayahNum, refLabel)
    local th = getTheme()
    local fSize = getFontSize()
    local taf = getSelectedTafseer()

    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.setPadding(24, 20, 24, 20)

    local headerTv = TextView(ctx)
    headerTv.setText(taf.name .. "\nReference: " .. refLabel)
    headerTv.setTextSize(14)
    headerTv.setTypeface(nil, Typeface.BOLD)
    headerTv.setTextColor(th.accent)
    root.addView(headerTv)

    local scroll = ScrollView(ctx)
    local bodyBox = LinearLayout(ctx)
    bodyBox.setOrientation(LinearLayout.VERTICAL)
    bodyBox.setBackgroundColor(th.card)
    bodyBox.setPadding(22, 22, 22, 22)

    local tafseerTv = TextView(ctx)
    tafseerTv.setText("Loading Tafseer, please wait...")
    tafseerTv.setTextSize(fSize)
    tafseerTv.setTextColor(th.text)
    bodyBox.addView(tafseerTv)

    scroll.addView(bodyBox)
    scroll.setLayoutParams(LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 520))
    root.addView(scroll)

    local btnRow = LinearLayout(ctx)
    btnRow.setOrientation(LinearLayout.HORIZONTAL)

    local copyTafBtn = Button(ctx)
    copyTafBtn.setText("Copy Tafseer")
    copyTafBtn.setEnabled(false)
    btnRow.addView(copyTafBtn)

    local closeTafBtn = Button(ctx)
    closeTafBtn.setText("Close")
    btnRow.addView(closeTafBtn)

    root.addView(btnRow)

    local tafDlg = AlertDialog.Builder(ctx).setView(root).create()
    closeTafBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            tafDlg.dismiss()
        end
    })

    local loadedTafseerText = ""
    copyTafBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if loadedTafseerText ~= "" then
                copyToClipboard("Tafseer " .. refLabel, taf.name .. " (" .. refLabel .. ")\n\n" .. loadedTafseerText)
            end
        end
    })

    showOverlayDialog(tafDlg, false)

    local verseKey = tostring(surahNum) .. ":" .. tostring(ayahNum)
    local primaryUrl = "https://api.quran.com/api/v4/tafsirs/" .. tostring(taf.quranComId) .. "/by_ayah/" .. verseKey
    local fallbackUrl = "https://quranenc.com/api/v1/translation/aya/" .. taf.quranEncKey .. "/" .. tostring(surahNum) .. "/" .. tostring(ayahNum)

    fetchUrlAsync(primaryUrl, function(ok, res)
        local parsedText = ""
        if ok then
            pcall(function()
                local jObj = JSONObject(res)
                if jObj.has("tafsir") then
                    local raw = jObj.getJSONObject("tafsir").getString("text")
                    parsedText = stripHtmlTags(raw)
                end
            end)
        end

        if parsedText ~= "" then
            loadedTafseerText = parsedText
            tafseerTv.setText(parsedText)
            copyTafBtn.setEnabled(true)
        else
            fetchUrlAsync(fallbackUrl, function(okFb, resFb)
                local fbText = ""
                if okFb then
                    pcall(function()
                        local rObj = JSONObject(resFb).getJSONObject("result")
                        if rObj.has("footnotes") and rObj.getString("footnotes") ~= "" then
                            fbText = stripHtmlTags(rObj.getString("footnotes"))
                        elseif rObj.has("translation") then
                            fbText = stripHtmlTags(rObj.getString("translation"))
                        end
                    end)
                end
                if fbText ~= "" then
                    loadedTafseerText = fbText
                    tafseerTv.setText(fbText)
                    copyTafBtn.setEnabled(true)
                else
                    tafseerTv.setText("Tafseer could not be loaded for this Ayah. Please check your internet connection or try another Tafseer in Settings.")
                end
            end)
        end
    end)
end

showMainScreen = function()
    stopAudio()
    local th = getTheme()
    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.addView(buildHeader())

    local menuItems = {
        "1. Holy Quran (Swipe Arabic -> Urdu + Tafseer & Audio)",
        "2. Hadith Books (6 Books - Dropdown, Swipe & Auto-TTS)",
        "3. Masnoon Duain & Azkar (60 Duas - Arabic & Urdu Swipe)",
        "4. 99 Names of Allah (Asma-ul-Husna - Arabic & Urdu Swipe)",
        "5. Live Prayer Times & Hijri Calendar (City-Based)",
        "6. Digital Tasbeeh Counter (Presets & Target Alerts)",
        "7. Settings (Tafseer, Translator, Updates & Telegram)"
    }

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local lv = createListView(menuItems, function(pos)
        dlg.dismiss()
        if pos == 0 then showQariSelection()
        elseif pos == 1 then showHadithBooksDropdown()
        elseif pos == 2 then showDuasViewer()
        elseif pos == 3 then showAsmaUlHusnaViewer()
        elseif pos == 4 then showPrayerTimes()
        elseif pos == 5 then showTasbeeh()
        elseif pos == 6 then showSettings()
        end
    end)
    lv.setLayoutParams(LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 720))
    root.addView(lv)

    local closeBtn = Button(ctx)
    closeBtn.setText("Close Islamic Hub Pro")
    closeBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            stopAudio()
            shutdownTTS()
            dlg.dismiss()
        end
    })
    root.addView(closeBtn)

    showOverlayDialog(dlg, false)
    checkForPluginUpdates(false)
end

showQariSelection = function()
    stopAudio()
    local th = getTheme()
    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.addView(buildHeader())

    local box = LinearLayout(ctx)
    box.setOrientation(LinearLayout.VERTICAL)
    box.setPadding(28, 28, 28, 28)

    local lbl = TextView(ctx)
    lbl.setText("Step 1: Select Qari (Reciter Voice):")
    lbl.setTextSize(17)
    lbl.setTypeface(nil, Typeface.BOLD)
    lbl.setTextColor(th.accent)
    box.addView(lbl)

    local qariNames = {}
    for i = 1, #QARI_LIST do
        table.insert(qariNames, QARI_LIST[i].name)
    end
    local spQari = createDropdown(qariNames)
    local savedIdx = prefs.getInt("saved_qari_idx", 1) - 1
    if savedIdx >= 0 and savedIdx < #QARI_LIST then
        spQari.setSelection(savedIdx)
    end
    box.addView(spQari)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local nextBtn = Button(ctx)
    nextBtn.setText("Continue to Quran Selection >")
    nextBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local idx = spQari.getSelectedItemPosition() + 1
            selectedQari = QARI_LIST[idx] or QARI_LIST[1]
            prefs.edit().putInt("saved_qari_idx", idx).apply()
            dlg.dismiss()
            showQuranDropdowns()
        end
    })
    box.addView(nextBtn)

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    box.addView(backBtn)

    root.addView(box)
    showOverlayDialog(dlg, false)
end

showQuranDropdowns = function()
    stopAudio()
    local th = getTheme()
    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.addView(buildHeader())

    local scroll = ScrollView(ctx)
    local box = LinearLayout(ctx)
    box.setOrientation(LinearLayout.VERTICAL)
    box.setPadding(28, 20, 28, 24)

    local tr = getSelectedTranslator()
    local taf = getSelectedTafseer()
    local qariBanner = TextView(ctx)
    qariBanner.setText("Qari: " .. selectedQari.name .. "\nTranslation: " .. tr.name .. "\nTafseer: " .. taf.name)
    qariBanner.setTextSize(13)
    qariBanner.setTypeface(nil, Typeface.BOLD)
    qariBanner.setTextColor(th.text)
    box.addView(qariBanner)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local savedTitle = prefs.getString("bm_title", "")
    if savedTitle ~= "" then
        local resumeQuranBtn = Button(ctx)
        resumeQuranBtn.setText(">> Resume Last Read: " .. savedTitle)
        resumeQuranBtn.setOnClickListener(View.OnClickListener{
            onClick = function(v)
                local bTitle = prefs.getString("bm_title", "")
                local bKind = prefs.getString("bm_kind", "SURAH")
                local bNum = prefs.getInt("bm_num", 1)
                local bSlide = prefs.getInt("bm_slide", 1)
                dlg.dismiss()
                showQuranViewer(bTitle, bKind, bNum, bSlide)
            end
        })
        box.addView(resumeQuranBtn)
    end

    local changeQariBtn = Button(ctx)
    changeQariBtn.setText("Change Qari")
    changeQariBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showQariSelection()
        end
    })
    box.addView(changeQariBtn)

    local lblSurah = TextView(ctx)
    lblSurah.setText("\n1. Surah by Surah:")
    lblSurah.setTypeface(nil, Typeface.BOLD)
    lblSurah.setTextColor(th.accent)
    box.addView(lblSurah)

    local spSurah = createDropdown(SURAH_NAMES)
    box.addView(spSurah)

    local btnSurah = Button(ctx)
    btnSurah.setText("Open Selected Surah")
    btnSurah.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local sNum = spSurah.getSelectedItemPosition() + 1
            dlg.dismiss()
            showQuranViewer(SURAH_NAMES[sNum], "SURAH", sNum, 1)
        end
    })
    box.addView(btnSurah)

    local lblPara = TextView(ctx)
    lblPara.setText("\n2. Para / Juz by Para:")
    lblPara.setTypeface(nil, Typeface.BOLD)
    lblPara.setTextColor(th.accent)
    box.addView(lblPara)

    local paraList = {}
    for i = 1, 30 do
        table.insert(paraList, "Para / Juz " .. i)
    end
    local spPara = createDropdown(paraList)
    box.addView(spPara)

    local btnPara = Button(ctx)
    btnPara.setText("Open Selected Para")
    btnPara.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local pNum = spPara.getSelectedItemPosition() + 1
            dlg.dismiss()
            showQuranViewer("Para / Juz " .. pNum, "PARA", pNum, 1)
        end
    })
    box.addView(btnPara)

    local lblRuku = TextView(ctx)
    lblRuku.setText("\n3. Ruku by Ruku:")
    lblRuku.setTypeface(nil, Typeface.BOLD)
    lblRuku.setTextColor(th.accent)
    box.addView(lblRuku)

    local rukuList = {}
    for i = 1, 556 do
        table.insert(rukuList, "Ruku # " .. i)
    end
    local spRuku = createDropdown(rukuList)
    box.addView(spRuku)

    local btnRuku = Button(ctx)
    btnRuku.setText("Open Selected Ruku")
    btnRuku.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local rNum = spRuku.getSelectedItemPosition() + 1
            dlg.dismiss()
            showQuranViewer("Ruku # " .. rNum, "RUKU", rNum, 1)
        end
    })
    box.addView(btnRuku)

    local lblAyat = TextView(ctx)
    lblAyat.setText("\n4. Jump to Specific Ayat of Selected Surah:")
    lblAyat.setTypeface(nil, Typeface.BOLD)
    lblAyat.setTextColor(th.accent)
    box.addView(lblAyat)

    local spAyat = Spinner(ctx)
    local function updateAyatDropdown(surahIdx)
        local maxAyahs = SURAH_AYAH_COUNTS[surahIdx] or 7
        local ayatItems = {}
        for i = 1, maxAyahs do
            table.insert(ayatItems, "Ayat " .. i)
        end
        local aAdapter = ArrayAdapter(ctx, android.R.layout.simple_spinner_item, ayatItems)
        aAdapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item)
        spAyat.setAdapter(aAdapter)
    end
    updateAyatDropdown(1)

    spSurah.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
        onItemSelected = function(parent, view, pos, id)
            updateAyatDropdown(pos + 1)
        end,
        onNothingSelected = function(parent) end
    })
    box.addView(spAyat)

    local btnAyat = Button(ctx)
    btnAyat.setText("Open from Selected Ayat")
    btnAyat.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local sNum = spSurah.getSelectedItemPosition() + 1
            local aNum = spAyat.getSelectedItemPosition() + 1
            dlg.dismiss()
            local startSlide = (aNum - 1) * 2 + 1
            showQuranViewer(SURAH_NAMES[sNum], "SURAH", sNum, startSlide)
        end
    })
    box.addView(btnAyat)

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    box.addView(backBtn)

    scroll.addView(box)
    root.addView(scroll)
    showOverlayDialog(dlg, false)
end

showQuranViewer = function(title, kind, numVal, startSlide)
    stopAudio()
    currentSpeedIdx = 2

    local th = getTheme()
    local fSize = getFontSize()
    local tr = getSelectedTranslator()
    local aMode = getAudioMode()
    local slides = {}
    local currentSlideIdx = startSlide or 1

    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.setPadding(22, 18, 22, 18)

    local titleTv = TextView(ctx)
    titleTv.setText(title .. " | " .. selectedQari.name)
    titleTv.setTextSize(14)
    titleTv.setTypeface(nil, Typeface.BOLD)
    titleTv.setTextColor(th.accent)
    root.addView(titleTv)

    local counterTv = TextView(ctx)
    counterTv.setText("Loading...")
    counterTv.setTextSize(14)
    counterTv.setTypeface(nil, Typeface.BOLD)
    counterTv.setTextColor(th.text)
    root.addView(counterTv)

    local audioStatusTv = TextView(ctx)
    audioStatusTv.setText("Audio: Ready")
    audioStatusTv.setTextSize(12)
    audioStatusTv.setTextColor(th.subText)
    root.addView(audioStatusTv)

    local timeTv = TextView(ctx)
    timeTv.setText("00:00 / 00:00")
    timeTv.setTextSize(12)
    timeTv.setTextColor(th.text)
    root.addView(timeTv)

    local seekBar = SeekBar(ctx)
    seekBar.setEnabled(false)
    root.addView(seekBar)

    local ctrlRow1 = LinearLayout(ctx)
    ctrlRow1.setOrientation(LinearLayout.HORIZONTAL)

    local playPauseBtn = Button(ctx)
    playPauseBtn.setText("Play")
    playPauseBtn.setEnabled(false)
    ctrlRow1.addView(playPauseBtn)

    local cancelAudioBtn = Button(ctx)
    cancelAudioBtn.setText("Stop / Cancel Audio")
    cancelAudioBtn.setEnabled(false)
    ctrlRow1.addView(cancelAudioBtn)

    local speedBtn = Button(ctx)
    speedBtn.setText("Speed: 1.0x")
    speedBtn.setEnabled(false)
    ctrlRow1.addView(speedBtn)

    root.addView(ctrlRow1)

    local ctrlRow2 = LinearLayout(ctx)
    ctrlRow2.setOrientation(LinearLayout.HORIZONTAL)

    local rewBtn = Button(ctx)
    rewBtn.setText("<< -10s")
    rewBtn.setEnabled(false)
    ctrlRow2.addView(rewBtn)

    local fwdBtn = Button(ctx)
    fwdBtn.setText("+10s >>")
    fwdBtn.setEnabled(false)
    ctrlRow2.addView(fwdBtn)

    root.addView(ctrlRow2)

    local cardScroll = ScrollView(ctx)
    local cardBox = LinearLayout(ctx)
    cardBox.setOrientation(LinearLayout.VERTICAL)
    cardBox.setBackgroundColor(th.card)
    cardBox.setPadding(24, 24, 24, 24)

    local singleTextTv = TextView(ctx)
    singleTextTv.setText("Loading Quran, please wait...")
    singleTextTv.setTextSize(fSize + 2)
    singleTextTv.setTextColor(th.text)
    singleTextTv.setTypeface(nil, Typeface.BOLD)
    cardBox.addView(singleTextTv)

    -- View Tafseer Button (Visible when Tafseer Mode = 4 is active)
    local viewTafseerBtn = Button(ctx)
    viewTafseerBtn.setText("View Tafseer (" .. getSelectedTafseer().name .. ")")
    viewTafseerBtn.setVisibility((aMode == 4) and View.VISIBLE or View.GONE)
    viewTafseerBtn.setEnabled(false)
    cardBox.addView(viewTafseerBtn)

    cardScroll.addView(cardBox)
    local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 420)
    cardScroll.setLayoutParams(lp)
    root.addView(cardScroll)

    local shareRow = LinearLayout(ctx)
    shareRow.setOrientation(LinearLayout.HORIZONTAL)

    local copyBtn = Button(ctx)
    copyBtn.setText("Copy Ayat")
    copyBtn.setEnabled(false)
    shareRow.addView(copyBtn)

    local shareBtn = Button(ctx)
    shareBtn.setText("Share (WhatsApp)")
    shareBtn.setEnabled(false)
    shareRow.addView(shareBtn)

    root.addView(shareRow)

    local navRow = LinearLayout(ctx)
    navRow.setOrientation(LinearLayout.HORIZONTAL)

    local prevBtn = Button(ctx)
    prevBtn.setText("< Previous")
    prevBtn.setEnabled(false)
    navRow.addView(prevBtn)

    local nextBtn = Button(ctx)
    nextBtn.setText("Next (Swipe) >")
    nextBtn.setEnabled(false)
    navRow.addView(nextBtn)

    root.addView(navRow)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Quran Dropdowns")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            stopAudio()
            dlg.dismiss()
            showQuranDropdowns()
        end
    })
    root.addView(backBtn)

    local function startTimerLoop()
        stopTimer()
        timerRunnable = luajava.createProxy("java.lang.Runnable", {
            run = function()
                if activePlayer ~= nil and isPrepared then
                    pcall(function()
                        local cur = activePlayer.getCurrentPosition()
                        local dur = activePlayer.getDuration()
                        timeTv.setText(formatMillis(cur) .. " / " .. formatMillis(dur))
                        if dur > 0 then
                            seekBar.setMax(dur)
                            seekBar.setProgress(cur)
                        end
                    end)
                    uiHandler.postDelayed(timerRunnable, 400)
                end
            end
        })
        uiHandler.post(timerRunnable)
    end

    local function preloadNextAudio(idx)
        releasePreloaded()
        local modeNow = getAudioMode()
        local targetIdx = idx + 1
        while targetIdx <= #slides do
            local s = slides[targetIdx]
            if (modeNow == 1 or modeNow == 4) or (modeNow == 2 and s.lang == "AR") or (modeNow == 3 and s.lang == "UR") then
                nextPreloadedUrl = s.audioUrl
                nextPlayer = MediaPlayer()
                nextPlayer.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
                pcall(function()
                    nextPlayer.setDataSource(nextPreloadedUrl)
                    nextPlayer.prepareAsync()
                    nextPlayer.setOnPreparedListener(MediaPlayer.OnPreparedListener{
                        onPrepared = function(mp)
                            nextReady = true
                        end
                    })
                    nextPlayer.setOnErrorListener(MediaPlayer.OnErrorListener{
                        onError = function(mp, w, e)
                            releasePreloaded()
                            return true
                        end
                    })
                end)
                break
            end
            targetIdx = targetIdx + 1
        end
    end

    local renderSlide, playSlideAudio

    playSlideAudio = function(idx)
        if idx < 1 or idx > #slides then
            playPauseBtn.setText("Play")
            audioStatusTv.setText("Audio: Completed")
            return
        end

        local modeNow = getAudioMode()
        local s = slides[idx]

        if (modeNow == 2 and s.lang == "UR") or (modeNow == 3 and s.lang == "AR") then
            if idx < #slides then
                renderSlide(idx + 1, true)
            else
                playPauseBtn.setText("Play")
                audioStatusTv.setText("Audio: Completed")
            end
            return
        end

        playToken = playToken + 1
        local myToken = playToken

        stopTimer()
        isPrepared = false
        if activePlayer ~= nil then
            pcall(function()
                activePlayer.stop()
                activePlayer.release()
            end)
            activePlayer = nil
        end

        audioStatusTv.setText("Playing: " .. s.label)

        local function attachCompletion(mp)
            mp.setOnCompletionListener(MediaPlayer.OnCompletionListener{
                onCompletion = function(p)
                    if myToken ~= playToken then return end
                    stopTimer()
                    if currentSlideIdx < #slides then
                        renderSlide(currentSlideIdx + 1, true)
                    else
                        playPauseBtn.setText("Play")
                        audioStatusTv.setText("Audio: Completed")
                    end
                end
            })
            mp.setOnErrorListener(MediaPlayer.OnErrorListener{
                onError = function(p, w, e)
                    if myToken ~= playToken then return true end
                    stopTimer()
                    audioStatusTv.setText("Audio error, skipping...")
                    if currentSlideIdx < #slides then
                        renderSlide(currentSlideIdx + 1, true)
                    else
                        playPauseBtn.setText("Play")
                    end
                    return true
                end
            })
        end

        if nextPlayer ~= nil and nextReady and nextPreloadedUrl == s.audioUrl then
            activePlayer = nextPlayer
            nextPlayer = nil
            nextPreloadedUrl = nil
            nextReady = false
            isPrepared = true
            seekBar.setEnabled(true)
            applyPlaybackSpeed(activePlayer, SPEED_VALUES[currentSpeedIdx])
            attachCompletion(activePlayer)
            activePlayer.start()
            playPauseBtn.setText("Pause")
            startTimerLoop()
            preloadNextAudio(idx)
            return
        end

        releasePreloaded()
        playPauseBtn.setText("Loading...")
        audioStatusTv.setText("Buffering: " .. s.label)

        uiHandler.postDelayed(luajava.createProxy("java.lang.Runnable", {
            run = function()
                if myToken == playToken and not isPrepared then
                    stopAudio()
                    playPauseBtn.setText("Play")
                    audioStatusTv.setText("Audio timed out. Tap Play to retry.")
                end
            end
        }), 12000)

        activePlayer = MediaPlayer()
        activePlayer.setAudioAttributes(
            AudioAttributes.Builder()
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                .build()
        )
        pcall(function()
            activePlayer.setDataSource(s.audioUrl)
            activePlayer.prepareAsync()
            activePlayer.setOnPreparedListener(MediaPlayer.OnPreparedListener{
                onPrepared = function(mp)
                    if myToken ~= playToken then
                        pcall(function() mp.release() end)
                        return
                    end
                    isPrepared = true
                    seekBar.setEnabled(true)
                    applyPlaybackSpeed(mp, SPEED_VALUES[currentSpeedIdx])
                    mp.start()
                    playPauseBtn.setText("Pause")
                    audioStatusTv.setText("Playing: " .. s.label)
                    startTimerLoop()
                    preloadNextAudio(idx)
                end
            })
            attachCompletion(activePlayer)
        end)
    end

    renderSlide = function(idx, autoPlay)
        if #slides == 0 then return end
        if idx < 1 then idx = 1 end
        if idx > #slides then idx = #slides end
        currentSlideIdx = idx
        saveQuranBookmark(title, kind, numVal, currentSlideIdx)

        local s = slides[currentSlideIdx]
        counterTv.setText(s.label .. "  (" .. currentSlideIdx .. "/" .. #slides .. ")")
        singleTextTv.setText(s.text)
        if s.lang == "AR" then
            singleTextTv.setTextSize(fSize + 3)
            singleTextTv.setTypeface(nil, Typeface.BOLD)
        else
            singleTextTv.setTextSize(fSize)
            singleTextTv.setTypeface(nil, Typeface.NORMAL)
        end
        cardScroll.scrollTo(0, 0)

        if autoPlay then
            playSlideAudio(currentSlideIdx)
        else
            stopAudio()
            timeTv.setText("00:00 / 00:00")
            seekBar.setProgress(0)
            seekBar.setEnabled(false)
            playPauseBtn.setText("Play")
            audioStatusTv.setText("Ready: " .. s.label)
            preloadNextAudio(currentSlideIdx - 1)
        end
    end

    viewTafseerBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if #slides == 0 then return end
            local s = slides[currentSlideIdx]
            if s ~= nil and s.surahNum ~= nil and s.ayahNum ~= nil then
                showTafseerPopup(s.surahNum, s.ayahNum, s.baseRef)
            end
        end
    })

    local function getFormattedAyahPair()
        if #slides == 0 then return "" end
        local arIdx = (currentSlideIdx % 2 == 1) and currentSlideIdx or (currentSlideIdx - 1)
        local urIdx = arIdx + 1
        local sAr = slides[arIdx]
        local sUr = slides[urIdx]
        if sAr ~= nil and sUr ~= nil then
            return title .. " (" .. sAr.baseRef .. ")\n\n" .. sAr.text .. "\n\nTranslation (" .. tr.name .. "):\n" .. sUr.text
        elseif sAr ~= nil then
            return title .. " - " .. sAr.label .. "\n\n" .. sAr.text
        end
        return ""
    end

    copyBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local txt = getFormattedAyahPair()
            if txt ~= "" then copyToClipboard("Quran Ayat", txt) end
        end
    })

    shareBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local txt = getFormattedAyahPair()
            if txt ~= "" then shareTextExternal(txt) end
        end
    })

    local downX, downY = 0, 0
    local swipeTouchListener = View.OnTouchListener{
        onTouch = function(v, event)
            local action = event.getAction()
            if action == MotionEvent.ACTION_DOWN then
                downX = event.getX()
                downY = event.getY()
            elseif action == MotionEvent.ACTION_UP then
                local diffX = event.getX() - downX
                local diffY = event.getY() - downY
                if math.abs(diffX) > math.abs(diffY) and math.abs(diffX) > 90 then
                    local wasPlaying = (activePlayer ~= nil and isPrepared and activePlayer.isPlaying())
                    if diffX < 0 then
                        if currentSlideIdx < #slides then
                            renderSlide(currentSlideIdx + 1, wasPlaying)
                        else
                            notifyUser("End reached")
                        end
                    else
                        if currentSlideIdx > 1 then
                            renderSlide(currentSlideIdx - 1, wasPlaying)
                        else
                            notifyUser("Beginning")
                        end
                    end
                    return true
                end
            end
            return false
        end
    }
    cardScroll.setOnTouchListener(swipeTouchListener)
    cardBox.setOnTouchListener(swipeTouchListener)
    singleTextTv.setOnTouchListener(swipeTouchListener)

    prevBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if currentSlideIdx > 1 then
                local wasPlaying = (activePlayer ~= nil and isPrepared and activePlayer.isPlaying())
                renderSlide(currentSlideIdx - 1, wasPlaying)
            else
                notifyUser("Beginning")
            end
        end
    })

    nextBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if currentSlideIdx < #slides then
                local wasPlaying = (activePlayer ~= nil and isPrepared and activePlayer.isPlaying())
                renderSlide(currentSlideIdx + 1, wasPlaying)
            else
                notifyUser("End reached")
            end
        end
    })

    seekBar.setOnSeekBarChangeListener(SeekBar.OnSeekBarChangeListener{
        onProgressChanged = function(sb, progress, fromUser)
            if fromUser and activePlayer ~= nil and isPrepared then
                pcall(function() activePlayer.seekTo(progress) end)
            end
        end,
        onStartTrackingTouch = function(sb) end,
        onStopTrackingTouch = function(sb) end
    })

    playPauseBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if activePlayer == nil then
                playSlideAudio(currentSlideIdx)
            elseif isPrepared then
                if activePlayer.isPlaying() then
                    activePlayer.pause()
                    stopTimer()
                    playPauseBtn.setText("Play")
                else
                    applyPlaybackSpeed(activePlayer, SPEED_VALUES[currentSpeedIdx])
                    activePlayer.start()
                    playPauseBtn.setText("Pause")
                    startTimerLoop()
                end
            end
        end
    })

    cancelAudioBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            stopAudio()
            timeTv.setText("00:00 / 00:00")
            seekBar.setProgress(0)
            seekBar.setEnabled(false)
            playPauseBtn.setText("Play")
            audioStatusTv.setText("Audio Stopped / Cancelled")
        end
    })

    rewBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if activePlayer ~= nil and isPrepared then
                pcall(function()
                    local pos = activePlayer.getCurrentPosition() - 10000
                    if pos < 0 then pos = 0 end
                    activePlayer.seekTo(pos)
                end)
            else
                notifyUser("Press Play first")
            end
        end
    })

    fwdBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            if activePlayer ~= nil and isPrepared then
                pcall(function()
                    local dur = activePlayer.getDuration()
                    local pos = activePlayer.getCurrentPosition() + 10000
                    if dur > 0 and pos > dur then pos = dur end
                    activePlayer.seekTo(pos)
                end)
            else
                notifyUser("Press Play first")
            end
        end
    })

    speedBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            currentSpeedIdx = currentSpeedIdx + 1
            if currentSpeedIdx > #SPEED_VALUES then
                currentSpeedIdx = 1
            end
            speedBtn.setText("Speed: " .. SPEED_LABELS[currentSpeedIdx])
            if activePlayer ~= nil and isPrepared then
                applyPlaybackSpeed(activePlayer, SPEED_VALUES[currentSpeedIdx])
            end
        end
    })

    showOverlayDialog(dlg, true)

    local function buildSlidesAndStart(arAyahs, urAyahs, hasSurahObj)
        slides = {}
        for i = 0, arAyahs.length() - 1 do
            local a = arAyahs.getJSONObject(i)
            local globalNum = a.getInt("number")
            local numInSurah = a.getInt("numberInSurah")
            local sNumForAyah = numVal
            local refLabel = "Ayat " .. numInSurah
            if hasSurahObj then
                local sInfo = a.getJSONObject("surah")
                sNumForAyah = sInfo.getInt("number")
                refLabel = sInfo.getString("englishName") .. " " .. sNumForAyah .. ":" .. numInSurah
            end
            local urText = ""
            if urAyahs ~= nil and i < urAyahs.length() then
                urText = urAyahs.getJSONObject(i).getString("text")
            end

            table.insert(slides, {
                lang = "AR",
                surahNum = sNumForAyah,
                ayahNum = numInSurah,
                baseRef = refLabel,
                label = refLabel .. " [Arabic]",
                text = a.getString("text"),
                audioUrl = "https://cdn.islamic.network/quran/audio/64/" .. selectedQari.id .. "/" .. globalNum .. ".mp3"
            })
            table.insert(slides, {
                lang = "UR",
                surahNum = sNumForAyah,
                ayahNum = numInSurah,
                baseRef = refLabel,
                label = refLabel .. " [Urdu Translation]",
                text = urText,
                audioUrl = "https://cdn.islamic.network/quran/audio/64/ur.khan/" .. globalNum .. ".mp3"
            })
        end

        if #slides > 0 then
            playPauseBtn.setEnabled(true)
            cancelAudioBtn.setEnabled(true)
            rewBtn.setEnabled(true)
            fwdBtn.setEnabled(true)
            speedBtn.setEnabled(true)
            copyBtn.setEnabled(true)
            shareBtn.setEnabled(true)
            prevBtn.setEnabled(true)
            nextBtn.setEnabled(true)
            viewTafseerBtn.setEnabled(true)
            renderSlide(currentSlideIdx, false)
        else
            singleTextTv.setText("No verses found.")
        end
    end

    if kind == "SURAH" then
        local url = "https://api.alquran.cloud/v1/surah/" .. numVal .. "/editions/quran-uthmani," .. tr.id
        fetchUrlAsync(url, function(ok, response)
            if not ok then
                singleTextTv.setText("Network error. Please check your internet connection.")
                return
            end
            local parseOk = pcall(function()
                local dataArr = JSONObject(response).getJSONArray("data")
                local arAyahs = dataArr.getJSONObject(0).getJSONArray("ayahs")
                local urAyahs = dataArr.getJSONObject(1).getJSONArray("ayahs")
                buildSlidesAndStart(arAyahs, urAyahs, false)
            end)
            if not parseOk then
                singleTextTv.setText("Could not load Surah data. Please try again.")
            end
        end)
    else
        local endpoint = (kind == "PARA") and "juz" or "ruku"
        local arUrl = "https://api.alquran.cloud/v1/" .. endpoint .. "/" .. numVal .. "/quran-uthmani"
        local urUrl = "https://api.alquran.cloud/v1/" .. endpoint .. "/" .. numVal .. "/" .. tr.id
        fetchUrlAsync(arUrl, function(okAr, resAr)
            if not okAr then
                singleTextTv.setText("Network error. Please check your internet connection.")
                return
            end
            fetchUrlAsync(urUrl, function(okUr, resUr)
                local parseOk = pcall(function()
                    local arAyahs = JSONObject(resAr).getJSONObject("data").getJSONArray("ayahs")
                    local urAyahs = nil
                    if okUr then
                        urAyahs = JSONObject(resUr).getJSONObject("data").getJSONArray("ayahs")
                    end
                    buildSlidesAndStart(arAyahs, urAyahs, true)
                end)
                if not parseOk then
                    singleTextTv.setText("Could not load data. Please try again.")
                end
            end)
        end)
    end
end

-- Step 1 for Hadith: Select Hadith Book from Dropdown + Hadith Number + Resume Option
showHadithBooksDropdown = function()
    stopAudio()
    local th = getTheme()
    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.addView(buildHeader())

    local scroll = ScrollView(ctx)
    local box = LinearLayout(ctx)
    box.setOrientation(LinearLayout.VERTICAL)
    box.setPadding(28, 24, 28, 24)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local savedBookIdx = prefs.getInt("h_bm_book_idx", 0)
    local savedHNum = prefs.getInt("h_bm_num", 0)
    local savedHSlide = prefs.getInt("h_bm_slide", 1)
    if savedBookIdx > 0 and savedHNum > 0 and HADITH_BOOKS[savedBookIdx] ~= nil then
        local savedBookObj = HADITH_BOOKS[savedBookIdx]
        local resumeHadithBtn = Button(ctx)
        resumeHadithBtn.setText(">> Resume Last Hadith: " .. savedBookObj.name .. " (#" .. savedHNum .. ")")
        resumeHadithBtn.setOnClickListener(View.OnClickListener{
            onClick = function(v)
                dlg.dismiss()
                showHadithViewer(savedBookIdx, savedBookObj, savedHNum, savedHSlide)
            end
        })
        box.addView(resumeHadithBtn)
    end

    local lblBook = TextView(ctx)
    lblBook.setText("\nStep 1: Select Hadith Book (Sihah-e-Sittah):")
    lblBook.setTextSize(17)
    lblBook.setTypeface(nil, Typeface.BOLD)
    lblBook.setTextColor(th.accent)
    box.addView(lblBook)

    local bookNames = {}
    for i = 1, #HADITH_BOOKS do
        table.insert(bookNames, HADITH_BOOKS[i].name)
    end
    local spBooks = createDropdown(bookNames)
    box.addView(spBooks)

    local lblNum = TextView(ctx)
    lblNum.setText("\nStep 2: Start from Hadith Number (Default: 1):")
    lblNum.setTextSize(15)
    lblNum.setTypeface(nil, Typeface.BOLD)
    lblNum.setTextColor(th.text)
    box.addView(lblNum)

    local numInput = EditText(ctx)
    numInput.setInputType(InputType.TYPE_CLASS_NUMBER)
    numInput.setText("1")
    numInput.setTextColor(th.text)
    box.addView(numInput)

    local openBtn = Button(ctx)
    openBtn.setText("Open Selected Hadith Book >")
    openBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local bookIdx = spBooks.getSelectedItemPosition() + 1
            local bookObj = HADITH_BOOKS[bookIdx] or HADITH_BOOKS[1]
            local hNum = tonumber(numInput.getText().toString()) or 1
            if hNum < 1 then hNum = 1 end
            if hNum > bookObj.maxCount then hNum = bookObj.maxCount end
            dlg.dismiss()
            showHadithViewer(bookIdx, bookObj, hNum, 1)
        end
    })
    box.addView(openBtn)

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    box.addView(backBtn)

    scroll.addView(box)
    root.addView(scroll)
    showOverlayDialog(dlg, false)
end

-- Step 2 for Hadith: Swipe Reader (Arabic -> Urdu) + Continuous Auto-Next TTS + Copy/Share
showHadithViewer = function(bookIdx, bookObj, startHadithNum, startSlide)
    stopAudio()
    currentSpeedIdx = 2

    local th = getTheme()
    local fSize = getFontSize()
    local currentHadithNum = startHadithNum or 1
    local slides = {}
    local currentSlideIdx = startSlide or 1
    local autoPlayHadith = false

    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.setPadding(22, 18, 22, 18)

    local titleTv = TextView(ctx)
    titleTv.setText(bookObj.name)
    titleTv.setTextSize(14)
    titleTv.setTypeface(nil, Typeface.BOLD)
    titleTv.setTextColor(th.accent)
    root.addView(titleTv)

    local counterTv = TextView(ctx)
    counterTv.setText("Loading Hadith #" .. currentHadithNum .. "...")
    counterTv.setTextSize(14)
    counterTv.setTypeface(nil, Typeface.BOLD)
    counterTv.setTextColor(th.text)
    root.addView(counterTv)

    local ttsStatusTv = TextView(ctx)
    ttsStatusTv.setText("Voice (TTS): Initializing...")
    ttsStatusTv.setTextSize(12)
    ttsStatusTv.setTextColor(th.subText)
    root.addView(ttsStatusTv)

    local ctrlRow = LinearLayout(ctx)
    ctrlRow.setOrientation(LinearLayout.HORIZONTAL)

    local speakBtn = Button(ctx)
    speakBtn.setText("Listen (TTS)")
    speakBtn.setEnabled(false)
    ctrlRow.addView(speakBtn)

    local stopTtsBtn = Button(ctx)
    stopTtsBtn.setText("Stop Voice")
    stopTtsBtn.setEnabled(false)
    ctrlRow.addView(stopTtsBtn)

    local speedBtn = Button(ctx)
    speedBtn.setText("Speed: 1.0x")
    ctrlRow.addView(speedBtn)

    root.addView(ctrlRow)

    local autoRow = LinearLayout(ctx)
    autoRow.setOrientation(LinearLayout.HORIZONTAL)

    local autoNextBtn = Button(ctx)
    autoNextBtn.setText("Auto-Next Voice: OFF")
    autoRow.addView(autoNextBtn)

    root.addView(autoRow)

    local cardScroll = ScrollView(ctx)
    local cardBox = LinearLayout(ctx)
    cardBox.setOrientation(LinearLayout.VERTICAL)
    cardBox.setBackgroundColor(th.card)
    cardBox.setPadding(24, 24, 24, 24)

    local singleTextTv = TextView(ctx)
    singleTextTv.setText("Loading Hadith, please wait...")
    singleTextTv.setTextSize(fSize + 1)
    singleTextTv.setTextColor(th.text)
    singleTextTv.setTypeface(nil, Typeface.BOLD)
    cardBox.addView(singleTextTv)

    cardScroll.addView(cardBox)
    local lp = LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 430)
    cardScroll.setLayoutParams(lp)
    root.addView(cardScroll)

    local shareRow = LinearLayout(ctx)
    shareRow.setOrientation(LinearLayout.HORIZONTAL)

    local copyBtn = Button(ctx)
    copyBtn.setText("Copy Hadith")
    copyBtn.setEnabled(false)
    shareRow.addView(copyBtn)

    local shareBtn = Button(ctx)
    shareBtn.setText("Share (WhatsApp)")
    shareBtn.setEnabled(false)
    shareRow.addView(shareBtn)

    root.addView(shareRow)

    local navRow = LinearLayout(ctx)
    navRow.setOrientation(LinearLayout.HORIZONTAL)

    local prevBtn = Button(ctx)
    prevBtn.setText("< Previous")
    prevBtn.setEnabled(false)
    navRow.addView(prevBtn)

    local nextBtn = Button(ctx)
    nextBtn.setText("Next (Swipe) >")
    nextBtn.setEnabled(false)
    navRow.addView(nextBtn)

    root.addView(navRow)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Hadith Books")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            autoPlayHadith = false
            stopAudio()
            dlg.dismiss()
            showHadithBooksDropdown()
        end
    })
    root.addView(backBtn)

    initTTS(function(ok)
        if ok then
            ttsStatusTv.setText("Voice (TTS): Ready")
            speakBtn.setEnabled(true)
            stopTtsBtn.setEnabled(true)
        else
            ttsStatusTv.setText("Voice (TTS): Not supported on device")
        end
    end)

    local renderSlide, loadHadithNumber, speakCurrentSlide

    speakCurrentSlide = function()
        if #slides == 0 then return end
        local s = slides[currentSlideIdx]
        if not ttsReady or ttsEngine == nil then
            notifyUser("TTS Voice is not ready yet")
            return
        end
        local loc = (s.lang == "AR") and Locale("ar") or Locale("ur", "PK")
        local ok = speakWithTTS(s.text, loc, SPEED_VALUES[currentSpeedIdx], function()
            if autoPlayHadith then
                renderSlide(currentSlideIdx + 1, true)
            else
                ttsStatusTv.setText("Voice (TTS): Finished")
            end
        end)
        if ok then
            ttsStatusTv.setText("Speaking: " .. s.label)
        end
    end

    renderSlide = function(idx, triggerAutoSpeak)
        if #slides == 0 then return end
        if idx < 1 then
            if currentHadithNum > 1 then
                loadHadithNumber(currentHadithNum - 1, 2, triggerAutoSpeak)
            else
                autoPlayHadith = false
                autoNextBtn.setText("Auto-Next Voice: OFF")
                notifyUser("First Hadith of the book")
            end
            return
        elseif idx > #slides then
            if currentHadithNum < bookObj.maxCount then
                loadHadithNumber(currentHadithNum + 1, 1, triggerAutoSpeak)
            else
                autoPlayHadith = false
                autoNextBtn.setText("Auto-Next Voice: OFF")
                notifyUser("Last Hadith reached")
            end
            return
        end

        stopTTS()
        currentSlideIdx = idx
        saveHadithBookmark(bookIdx, bookObj.name, currentHadithNum, currentSlideIdx)

        local s = slides[currentSlideIdx]
        counterTv.setText(s.label .. "  (" .. currentSlideIdx .. "/2)")
        singleTextTv.setText(s.text)
        if s.lang == "AR" then
            singleTextTv.setTextSize(fSize + 2)
            singleTextTv.setTypeface(nil, Typeface.BOLD)
        else
            singleTextTv.setTextSize(fSize)
            singleTextTv.setTypeface(nil, Typeface.NORMAL)
        end
        cardScroll.scrollTo(0, 0)

        if triggerAutoSpeak then
            speakCurrentSlide()
        else
            ttsStatusTv.setText("Voice (TTS): Ready (" .. s.label .. ")")
        end
    end

    loadHadithNumber = function(hNum, initialSlide, triggerAutoSpeak)
        stopTTS()
        currentHadithNum = hNum
        counterTv.setText("Loading Hadith #" .. hNum .. "...")
        singleTextTv.setText("Fetching Arabic & Urdu Hadith #" .. hNum .. "...")
        prevBtn.setEnabled(false)
        nextBtn.setEnabled(false)

        local arUrl = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. bookObj.arSlug .. "/" .. hNum .. ".min.json"
        local urUrl = "https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@1/editions/" .. bookObj.urSlug .. "/" .. hNum .. ".min.json"

        fetchUrlAsync(arUrl, function(okAr, resAr)
            fetchUrlAsync(urUrl, function(okUr, resUr)
                local arText, urText = "", ""
                local parsed = pcall(function()
                    if okAr then
                        local arrAr = JSONObject(resAr).getJSONArray("hadiths")
                        if arrAr.length() > 0 then
                            arText = arrAr.getJSONObject(0).getString("text")
                        end
                    end
                    if okUr then
                        local arrUr = JSONObject(resUr).getJSONArray("hadiths")
                        if arrUr.length() > 0 then
                            urText = arrUr.getJSONObject(0).getString("text")
                        end
                    end
                end)

                if not parsed or (arText == "" and urText == "") then
                    local fb = OFFLINE_FALLBACK_HADITHS[((hNum - 1) % #OFFLINE_FALLBACK_HADITHS) + 1]
                    arText = fb.arabic
                    urText = fb.urdu
                    notifyUser("Showing offline Hadith (check internet for full book)")
                end

                if arText == "" then arText = "Arabic text not available for Hadith #" .. hNum end
                if urText == "" then urText = "Urdu translation not available for Hadith #" .. hNum end

                slides = {
                    { lang = "AR", label = "Hadith #" .. hNum .. " [Arabic]", text = arText },
                    { lang = "UR", label = "Hadith #" .. hNum .. " [Urdu Translation]", text = urText }
                }

                prevBtn.setEnabled(true)
                nextBtn.setEnabled(true)
                copyBtn.setEnabled(true)
                shareBtn.setEnabled(true)
                renderSlide(initialSlide or 1, triggerAutoSpeak)
            end)
        end)
    end

    local function getFormattedHadithPair()
        if #slides < 2 then return "" end
        return bookObj.name .. " - Hadith #" .. currentHadithNum .. "\n\n" .. slides[1].text .. "\n\nUrdu Translation:\n" .. slides[2].text
    end

    copyBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local txt = getFormattedHadithPair()
            if txt ~= "" then copyToClipboard("Hadith #" .. currentHadithNum, txt) end
        end
    })

    shareBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local txt = getFormattedHadithPair()
            if txt ~= "" then shareTextExternal(txt) end
        end
    })

    local downX, downY = 0, 0
    local swipeTouchListener = View.OnTouchListener{
        onTouch = function(v, event)
            local action = event.getAction()
            if action == MotionEvent.ACTION_DOWN then
                downX = event.getX()
                downY = event.getY()
            elseif action == MotionEvent.ACTION_UP then
                local diffX = event.getX() - downX
                local diffY = event.getY() - downY
                if math.abs(diffX) > math.abs(diffY) and math.abs(diffX) > 90 then
                    if diffX < 0 then
                        renderSlide(currentSlideIdx + 1, autoPlayHadith)
                    else
                        renderSlide(currentSlideIdx - 1, autoPlayHadith)
                    end
                    return true
                end
            end
            return false
        end
    }
    cardScroll.setOnTouchListener(swipeTouchListener)
    cardBox.setOnTouchListener(swipeTouchListener)
    singleTextTv.setOnTouchListener(swipeTouchListener)

    prevBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            renderSlide(currentSlideIdx - 1, autoPlayHadith)
        end
    })

    nextBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            renderSlide(currentSlideIdx + 1, autoPlayHadith)
        end
    })

    speakBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            speakCurrentSlide()
        end
    })

    stopTtsBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            autoPlayHadith = false
            autoNextBtn.setText("Auto-Next Voice: OFF")
            stopTTS()
            ttsStatusTv.setText("Voice (TTS): Stopped")
        end
    })

    autoNextBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            autoPlayHadith = not autoPlayHadith
            if autoPlayHadith then
                autoNextBtn.setText("Auto-Next Voice: ON")
                speakCurrentSlide()
            else
                autoNextBtn.setText("Auto-Next Voice: OFF")
                stopTTS()
                ttsStatusTv.setText("Voice (TTS): Auto-Next OFF")
            end
        end
    })

    speedBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            currentSpeedIdx = currentSpeedIdx + 1
            if currentSpeedIdx > #SPEED_VALUES then
                currentSpeedIdx = 1
            end
            speedBtn.setText("Speed: " .. SPEED_LABELS[currentSpeedIdx])
        end
    })

    showOverlayDialog(dlg, true)
    loadHadithNumber(currentHadithNum, currentSlideIdx, false)
end

-- Section 3: 60 Masnoon Duain & Azkar (Pure Text + Swipe + Copy/Share — No TTS / No Audio Player)
showDuasViewer = function()
    stopAudio()
    local th = getTheme()
    local fSize = getFontSize()
    local duaIdx = 1
    local langSide = 1 -- 1 = Arabic, 2 = Urdu

    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.setPadding(22, 18, 22, 18)

    local titleTv = TextView(ctx)
    titleTv.setText("60 Masnoon Duain & Azkar (Offline)")
    titleTv.setTextSize(15)
    titleTv.setTypeface(nil, Typeface.BOLD)
    titleTv.setTextColor(th.accent)
    root.addView(titleTv)

    local spDua = createDropdown((function()
        local list = {}
        for i = 1, #MASNOON_DUAS do table.insert(list, MASNOON_DUAS[i].title) end
        return list
    end)())
    root.addView(spDua)

    local counterTv = TextView(ctx)
    counterTv.setTextSize(14)
    counterTv.setTypeface(nil, Typeface.BOLD)
    counterTv.setTextColor(th.text)
    root.addView(counterTv)

    local cardScroll = ScrollView(ctx)
    local cardBox = LinearLayout(ctx)
    cardBox.setOrientation(LinearLayout.VERTICAL)
    cardBox.setBackgroundColor(th.card)
    cardBox.setPadding(24, 24, 24, 24)

    local textTv = TextView(ctx)
    textTv.setTextColor(th.text)
    cardBox.addView(textTv)

    cardScroll.addView(cardBox)
    cardScroll.setLayoutParams(LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 460))
    root.addView(cardScroll)

    local shareRow = LinearLayout(ctx)
    shareRow.setOrientation(LinearLayout.HORIZONTAL)

    local copyBtn = Button(ctx)
    copyBtn.setText("Copy Dua")
    shareRow.addView(copyBtn)

    local shareBtn = Button(ctx)
    shareBtn.setText("Share (WhatsApp)")
    shareRow.addView(shareBtn)

    root.addView(shareRow)

    local navRow = LinearLayout(ctx)
    navRow.setOrientation(LinearLayout.HORIZONTAL)

    local prevBtn = Button(ctx)
    prevBtn.setText("< Previous")
    navRow.addView(prevBtn)

    local nextBtn = Button(ctx)
    nextBtn.setText("Next (Swipe) >")
    navRow.addView(nextBtn)

    root.addView(navRow)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    root.addView(backBtn)

    local function renderDua()
        local d = MASNOON_DUAS[duaIdx]
        if langSide == 1 then
            counterTv.setText(d.title .. " [Arabic] (" .. duaIdx .. "/" .. #MASNOON_DUAS .. ")")
            textTv.setText(d.arabic)
            textTv.setTextSize(fSize + 3)
            textTv.setTypeface(nil, Typeface.BOLD)
        else
            counterTv.setText(d.title .. " [Urdu Translation] (" .. duaIdx .. "/" .. #MASNOON_DUAS .. ")")
            textTv.setText(d.urdu)
            textTv.setTextSize(fSize)
            textTv.setTypeface(nil, Typeface.NORMAL)
        end
        cardScroll.scrollTo(0, 0)
    end

    local function stepNext()
        if langSide == 1 then
            langSide = 2
        else
            if duaIdx < #MASNOON_DUAS then
                duaIdx = duaIdx + 1
                langSide = 1
                spDua.setSelection(duaIdx - 1)
            else
                notifyUser("Last Dua reached")
                return
            end
        end
        renderDua()
    end

    local function stepPrev()
        if langSide == 2 then
            langSide = 1
        else
            if duaIdx > 1 then
                duaIdx = duaIdx - 1
                langSide = 2
                spDua.setSelection(duaIdx - 1)
            else
                notifyUser("First Dua")
                return
            end
        end
        renderDua()
    end

    spDua.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
        onItemSelected = function(parent, view, pos, id)
            if (pos + 1) ~= duaIdx then
                duaIdx = pos + 1
                langSide = 1
                renderDua()
            end
        end,
        onNothingSelected = function(parent) end
    })

    copyBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local d = MASNOON_DUAS[duaIdx]
            copyToClipboard(d.title, d.title .. "\n\n" .. d.arabic .. "\n\nTranslation:\n" .. d.urdu)
        end
    })

    shareBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local d = MASNOON_DUAS[duaIdx]
            shareTextExternal(d.title .. "\n\n" .. d.arabic .. "\n\nTranslation:\n" .. d.urdu)
        end
    })

    local downX, downY = 0, 0
    local swipeListener = View.OnTouchListener{
        onTouch = function(v, event)
            local act = event.getAction()
            if act == MotionEvent.ACTION_DOWN then
                downX = event.getX()
                downY = event.getY()
            elseif act == MotionEvent.ACTION_UP then
                local dx = event.getX() - downX
                local dy = event.getY() - downY
                if math.abs(dx) > math.abs(dy) and math.abs(dx) > 90 then
                    if dx < 0 then stepNext() else stepPrev() end
                    return true
                end
            end
            return false
        end
    }
    cardScroll.setOnTouchListener(swipeListener)
    cardBox.setOnTouchListener(swipeListener)
    textTv.setOnTouchListener(swipeListener)

    prevBtn.setOnClickListener(View.OnClickListener{ onClick = function(v) stepPrev() end })
    nextBtn.setOnClickListener(View.OnClickListener{ onClick = function(v) stepNext() end })

    renderDua()
    showOverlayDialog(dlg, false)
end

-- Section 4: 99 Names of Allah (Asma-ul-Husna) — Quran-Style Swipe Structure (Arabic Name -> Urdu Meaning — No Audio / No TTS)
showAsmaUlHusnaViewer = function()
    stopAudio()
    local th = getTheme()
    local fSize = getFontSize()
    local nameIdx = 1
    local langSide = 1 -- 1 = Arabic Name, 2 = Urdu Meaning

    local root = LinearLayout(ctx)
    root.setOrientation(LinearLayout.VERTICAL)
    root.setBackgroundColor(th.bg)
    root.setPadding(22, 18, 22, 18)

    local titleTv = TextView(ctx)
    titleTv.setText("99 Names of Allah (Asma-ul-Husna)")
    titleTv.setTextSize(15)
    titleTv.setTypeface(nil, Typeface.BOLD)
    titleTv.setTextColor(th.accent)
    root.addView(titleTv)

    local counterTv = TextView(ctx)
    counterTv.setTextSize(14)
    counterTv.setTypeface(nil, Typeface.BOLD)
    counterTv.setTextColor(th.text)
    root.addView(counterTv)

    local spNames = createDropdown((function()
        local list = {}
        for i = 1, #ASMA_UL_HUSNA do
            local item = ASMA_UL_HUSNA[i]
            table.insert(list, item.num .. ". " .. item.en .. " (" .. item.ar .. ")")
        end
        return list
    end)())
    root.addView(spNames)

    local cardScroll = ScrollView(ctx)
    local cardBox = LinearLayout(ctx)
    cardBox.setOrientation(LinearLayout.VERTICAL)
    cardBox.setBackgroundColor(th.card)
    cardBox.setPadding(24, 24, 24, 24)

    local singleTextTv = TextView(ctx)
    singleTextTv.setTextColor(th.text)
    cardBox.addView(singleTextTv)

    cardScroll.addView(cardBox)
    cardScroll.setLayoutParams(LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 460))
    root.addView(cardScroll)

    local shareRow = LinearLayout(ctx)
    shareRow.setOrientation(LinearLayout.HORIZONTAL)

    local copyBtn = Button(ctx)
    copyBtn.setText("Copy Name")
    shareRow.addView(copyBtn)

    local shareBtn = Button(ctx)
    shareBtn.setText("Share (WhatsApp)")
    shareRow.addView(shareBtn)

    root.addView(shareRow)

    local navRow = LinearLayout(ctx)
    navRow.setOrientation(LinearLayout.HORIZONTAL)

    local prevBtn = Button(ctx)
    prevBtn.setText("< Previous")
    navRow.addView(prevBtn)

    local nextBtn = Button(ctx)
    nextBtn.setText("Next (Swipe) >")
    navRow.addView(nextBtn)

    root.addView(navRow)

    local dlg = AlertDialog.Builder(ctx).setView(root).create()

    local backBtn = Button(ctx)
    backBtn.setText("< Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    root.addView(backBtn)

    local function renderSlide()
        local item = ASMA_UL_HUSNA[nameIdx]
        local totalSlides = #ASMA_UL_HUSNA * 2
        local currentSlideNum = (nameIdx - 1) * 2 + langSide

        if langSide == 1 then
            counterTv.setText(item.en .. " [Arabic]  (" .. currentSlideNum .. "/" .. totalSlides .. ")")
            singleTextTv.setText("Name #" .. item.num .. " / 99\n\n" .. item.ar .. "\n\n(" .. item.en .. ")")
            singleTextTv.setTextSize(fSize + 4)
            singleTextTv.setTypeface(nil, Typeface.BOLD)
        else
            counterTv.setText(item.en .. " [Urdu Meaning]  (" .. currentSlideNum .. "/" .. totalSlides .. ")")
            singleTextTv.setText("Name #" .. item.num .. " (" .. item.en .. ") — Urdu Meaning:\n\n" .. item.ur)
            singleTextTv.setTextSize(fSize + 1)
            singleTextTv.setTypeface(nil, Typeface.NORMAL)
        end
        cardScroll.scrollTo(0, 0)
    end

    local function stepNext()
        if langSide == 1 then
            langSide = 2
            renderSlide()
        else
            if nameIdx < #ASMA_UL_HUSNA then
                nameIdx = nameIdx + 1
                langSide = 1
                spNames.setSelection(nameIdx - 1)
                renderSlide()
            else
                notifyUser("99th Name reached")
            end
        end
    end

    local function stepPrev()
        if langSide == 2 then
            langSide = 1
            renderSlide()
        else
            if nameIdx > 1 then
                nameIdx = nameIdx - 1
                langSide = 2
                spNames.setSelection(nameIdx - 1)
                renderSlide()
            else
                notifyUser("First Name")
            end
        end
    end

    spNames.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
        onItemSelected = function(parent, view, pos, id)
            if (pos + 1) ~= nameIdx then
                nameIdx = pos + 1
                langSide = 1
                renderSlide()
            end
        end,
        onNothingSelected = function(parent) end
    })

    copyBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local item = ASMA_UL_HUSNA[nameIdx]
            copyToClipboard("Asma-ul-Husna #" .. item.num, item.num .. ". " .. item.ar .. " (" .. item.en .. ") — " .. item.ur)
        end
    })

    shareBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local item = ASMA_UL_HUSNA[nameIdx]
            shareTextExternal("Asma-ul-Husna #" .. item.num .. "\n\n" .. item.ar .. "\n" .. item.en .. "\nUrdu Meaning: " .. item.ur)
        end
    })

    local downX, downY = 0, 0
    local swipeListener = View.OnTouchListener{
        onTouch = function(v, event)
            local act = event.getAction()
            if act == MotionEvent.ACTION_DOWN then
                downX = event.getX()
                downY = event.getY()
            elseif act == MotionEvent.ACTION_UP then
                local dx = event.getX() - downX
                local dy = event.getY() - downY
                if math.abs(dx) > math.abs(dy) and math.abs(dx) > 90 then
                    if dx < 0 then stepNext() else stepPrev() end
                    return true
                end
            end
            return false
        end
    }
    cardScroll.setOnTouchListener(swipeListener)
    cardBox.setOnTouchListener(swipeListener)
    singleTextTv.setOnTouchListener(swipeListener)

    prevBtn.setOnClickListener(View.OnClickListener{ onClick = function(v) stepPrev() end })
    nextBtn.setOnClickListener(View.OnClickListener{ onClick = function(v) stepNext() end })

    renderSlide()
    showOverlayDialog(dlg, false)
end

showPrayerTimes = function()
    local th = getTheme()
    local savedCity = prefs.getString("user_city", "Rajanpur")

    local layout = LinearLayout(ctx)
    layout.setOrientation(LinearLayout.VERTICAL)
    layout.setPadding(28, 28, 28, 28)
    layout.setBackgroundColor(th.bg)

    local cityLbl = TextView(ctx)
    cityLbl.setText("City Name (Pakistan):")
    cityLbl.setTextColor(th.accent)
    cityLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(cityLbl)

    local cityInput = EditText(ctx)
    cityInput.setText(savedCity)
    cityInput.setTextColor(th.text)
    layout.addView(cityInput)

    local dlg = AlertDialog.Builder(ctx).setTitle("Live Prayer Times & Hijri Date").setView(layout).create()

    local fetchBtn = Button(ctx)
    fetchBtn.setText("Update Prayer Times")
    layout.addView(fetchBtn)

    local resultTv = TextView(ctx)
    resultTv.setText("\nFetching live timings for " .. savedCity .. "...")
    resultTv.setTextSize(16)
    resultTv.setTextColor(th.text)
    layout.addView(resultTv)

    local function loadCityTimings(cityName)
        local encoded = URLEncoder.encode(cityName, "UTF-8")
        local url = "https://api.aladhan.com/v1/timingsByCity?city=" .. encoded .. "&country=Pakistan&method=1"
        fetchUrlAsync(url, function(ok, res)
            if not ok then
                resultTv.setText("\nOffline Approximation (" .. cityName .. "):\nFajr: 05:15 AM\nDhuhr: 12:15 PM\nAsr: 03:30 PM\nMaghrib: 05:25 PM\nIsha: 06:50 PM")
                return
            end
            local parseOk, outStr = pcall(function()
                local j = JSONObject(res).getJSONObject("data")
                local t = j.getJSONObject("timings")
                local hijri = j.getJSONObject("date").getJSONObject("hijri")
                local hStr = hijri.getString("day") .. " " .. hijri.getJSONObject("month").getString("en") .. " " .. hijri.getString("year") .. " AH"
                return "\nCity: " .. cityName ..
                       "\nHijri Date: " .. hStr ..
                       "\n\nFajr: " .. t.getString("Fajr") ..
                       "\nSunrise: " .. t.getString("Sunrise") ..
                       "\nDhuhr: " .. t.getString("Dhuhr") ..
                       "\nAsr: " .. t.getString("Asr") ..
                       "\nMaghrib: " .. t.getString("Maghrib") ..
                       "\nIsha: " .. t.getString("Isha") ..
                       "\n\nQibla Direction: Approx 260° West"
            end)
            if parseOk then
                resultTv.setText(outStr)
            else
                resultTv.setText("\nCould not find city timings. Check city spelling.")
            end
        end)
    end

    fetchBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local c = cityInput.getText().toString()
            if c ~= "" then
                prefs.edit().putString("user_city", c).apply()
                resultTv.setText("\nLoading timings for " .. c .. "...")
                loadCityTimings(c)
            end
        end
    })

    local backBtn = Button(ctx)
    backBtn.setText("Back")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    layout.addView(backBtn)

    showOverlayDialog(dlg, false)
    loadCityTimings(savedCity)
end

-- Section 6: Digital Tasbeeh with Presets & 33/100 Target Alerts
showTasbeeh = function()
    local th = getTheme()
    local count = prefs.getInt("tasbeeh_count", 0)
    local savedPresetIdx = prefs.getInt("tasbeeh_preset_idx", 1)

    local layout = LinearLayout(ctx)
    layout.setOrientation(LinearLayout.VERTICAL)
    layout.setGravity(Gravity.CENTER)
    layout.setPadding(36, 36, 36, 36)
    layout.setBackgroundColor(th.bg)

    local presetLbl = TextView(ctx)
    presetLbl.setText("Select Zikr / Tasbeeh:")
    presetLbl.setTextColor(th.accent)
    presetLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(presetLbl)

    local spPreset = createDropdown(TASBEEH_PRESETS)
    if savedPresetIdx >= 1 and savedPresetIdx <= #TASBEEH_PRESETS then
        spPreset.setSelection(savedPresetIdx - 1)
    end
    spPreset.setOnItemSelectedListener(AdapterView.OnItemSelectedListener{
        onItemSelected = function(parent, view, pos, id)
            prefs.edit().putInt("tasbeeh_preset_idx", pos + 1).apply()
        end,
        onNothingSelected = function(parent) end
    })
    layout.addView(spPreset)

    local countTv = TextView(ctx)
    countTv.setText(tostring(count))
    countTv.setTextSize(46)
    countTv.setTextColor(th.text)
    countTv.setTypeface(nil, Typeface.BOLD)
    countTv.setGravity(Gravity.CENTER)
    layout.addView(countTv)

    local milestoneTv = TextView(ctx)
    milestoneTv.setText("Target Alerts: 33 & 100")
    milestoneTv.setTextSize(13)
    milestoneTv.setTextColor(th.subText)
    milestoneTv.setGravity(Gravity.CENTER)
    layout.addView(milestoneTv)

    local function triggerMilestoneAlert(msg)
        pcall(function()
            local vib = ctx.getSystemService(Context.VIBRATOR_SERVICE)
            if vib ~= nil then vib.vibrate(250) end
        end)
        notifyUser(msg)
        milestoneTv.setText(msg)
    end

    local tapBtn = Button(ctx)
    tapBtn.setText("Tap to Count (+1)")
    tapBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            count = count + 1
            prefs.edit().putInt("tasbeeh_count", count).apply()
            countTv.setText(tostring(count))
            if count == 33 then
                triggerMilestoneAlert("MashaAllah! 33 Tasbeeh Complete!")
            elseif count == 100 then
                triggerMilestoneAlert("MashaAllah! 100 Tasbeeh Complete!")
            elseif count % 100 == 0 then
                triggerMilestoneAlert("MashaAllah! " .. count .. " Tasbeeh Complete!")
            end
        end
    })
    layout.addView(tapBtn)

    local resetBtn = Button(ctx)
    resetBtn.setText("Reset Counter")
    resetBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            count = 0
            prefs.edit().putInt("tasbeeh_count", 0).apply()
            countTv.setText("0")
            milestoneTv.setText("Counter Reset (Target: 33 & 100)")
        end
    })
    layout.addView(resetBtn)

    local dlg = AlertDialog.Builder(ctx).setTitle("Digital Tasbeeh").setView(layout).create()

    local backBtn = Button(ctx)
    backBtn.setText("Back")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    layout.addView(backBtn)

    showOverlayDialog(dlg, false)
end

showSettings = function()
    local th = getTheme()
    local isDark = prefs.getBoolean("dark_mode", false)
    local curSize = getFontSize()
    local curAudioMode = getAudioMode()
    local curUrduIdx = prefs.getInt("saved_urdu_idx", 1)
    local curTafseerIdx = prefs.getInt("saved_tafseer_idx", 1)

    local scroll = ScrollView(ctx)
    local layout = LinearLayout(ctx)
    layout.setOrientation(LinearLayout.VERTICAL)
    layout.setPadding(28, 24, 28, 24)
    layout.setBackgroundColor(th.bg)

    local trLbl = TextView(ctx)
    trLbl.setText("Select Urdu Translator (Translation):")
    trLbl.setTextColor(th.accent)
    trLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(trLbl)

    local trNames = {}
    for i = 1, #URDU_TRANSLATORS do
        table.insert(trNames, URDU_TRANSLATORS[i].name)
    end
    local spUrduTr = createDropdown(trNames)
    spUrduTr.setSelection(curUrduIdx - 1)
    layout.addView(spUrduTr)

    local tafLbl = TextView(ctx)
    tafLbl.setText("\nSelect Urdu Tafseer:")
    tafLbl.setTextColor(th.accent)
    tafLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(tafLbl)

    local tafNames = {}
    for i = 1, #URDU_TAFASEER do
        table.insert(tafNames, URDU_TAFASEER[i].name)
    end
    local spTafseer = createDropdown(tafNames)
    spTafseer.setSelection(curTafseerIdx - 1)
    layout.addView(spTafseer)

    local audioLbl = TextView(ctx)
    audioLbl.setText("\nQuran Playback & Tafseer Mode:")
    audioLbl.setTextColor(th.accent)
    audioLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(audioLbl)

    local audioOptions = {
        "1. Arabic Tilawat + Urdu Translation Audio",
        "2. Arabic Tilawat Only",
        "3. Urdu Translation Audio Only",
        "4. Arabic Tilawat + Urdu Translation + Tafseer"
    }
    local spAudioMode = createDropdown(audioOptions)
    spAudioMode.setSelection(curAudioMode - 1)
    layout.addView(spAudioMode)

    local fontLbl = TextView(ctx)
    fontLbl.setText("\nText Font Size (Current: " .. curSize .. "):")
    fontLbl.setTextColor(th.accent)
    fontLbl.setTypeface(nil, Typeface.BOLD)
    layout.addView(fontLbl)

    local sizeOptions = { "Small (16)", "Medium (20)", "Large (24)", "Extra Large (28)" }
    local sizeVals = { 16, 20, 24, 28 }
    local spSize = createDropdown(sizeOptions)
    for i = 1, #sizeVals do
        if sizeVals[i] == curSize then spSize.setSelection(i - 1) end
    end
    layout.addView(spSize)

    local dlg = AlertDialog.Builder(ctx).setTitle("Settings & Developer Info").setView(scroll).create()

    local saveBtn = Button(ctx)
    saveBtn.setText("Save Settings")
    saveBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            local chosenTr = spUrduTr.getSelectedItemPosition() + 1
            local chosenTaf = spTafseer.getSelectedItemPosition() + 1
            local chosenMode = spAudioMode.getSelectedItemPosition() + 1
            local chosenSize = sizeVals[spSize.getSelectedItemPosition() + 1] or 20
            prefs.edit()
                .putInt("saved_urdu_idx", chosenTr)
                .putInt("saved_tafseer_idx", chosenTaf)
                .putInt("audio_mode", chosenMode)
                .putInt("font_size", chosenSize)
                .apply()
            notifyUser("Settings Saved!")
            dlg.dismiss()
            showSettings()
        end
    })
    layout.addView(saveBtn)

    local themeBtn = Button(ctx)
    themeBtn.setText(isDark and "Switch to Light Mode" or "Switch to Night Mode (Dark)")
    themeBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            prefs.edit().putBoolean("dark_mode", not isDark).apply()
            dlg.dismiss()
            showSettings()
        end
    })
    layout.addView(themeBtn)

    local checkUpdateBtn = Button(ctx)
    checkUpdateBtn.setText("Check for Plugin Updates")
    checkUpdateBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            notifyUser("Checking for updates...")
            checkForPluginUpdates(true)
        end
    })
    layout.addView(checkUpdateBtn)

    local devHeader = TextView(ctx)
    devHeader.setText("\n--- Developer Info & Community ---")
    devHeader.setTextColor(th.accent)
    devHeader.setTypeface(nil, Typeface.BOLD)
    layout.addView(devHeader)

    local info = TextView(ctx)
    info.setText(APP_NAME .. " (" .. APP_VERSION .. ")\n" .. DEV_CREDIT)
    info.setTextSize(15)
    info.setTextColor(th.text)
    layout.addView(info)

    local tgNote = TextView(ctx)
    tgNote.setText("\nFor new updates and more CSR plugins, join our official Telegram channel:")
    tgNote.setTextSize(13)
    tgNote.setTextColor(th.subText)
    layout.addView(tgNote)

    local tgJoinBtn = Button(ctx)
    tgJoinBtn.setText("Join Telegram Channel (Farhan Tech Lab)")
    tgJoinBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            openTelegramChannel()
        end
    })
    layout.addView(tgJoinBtn)

    local waFeedbackBtn = Button(ctx)
    waFeedbackBtn.setText("Send Feedback / Suggestion on WhatsApp")
    waFeedbackBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            openWhatsAppFeedback()
        end
    })
    layout.addView(waFeedbackBtn)

    local backBtn = Button(ctx)
    backBtn.setText("Back to Main Menu")
    backBtn.setOnClickListener(View.OnClickListener{
        onClick = function(v)
            dlg.dismiss()
            showMainScreen()
        end
    })
    layout.addView(backBtn)

    scroll.addView(layout)
    showOverlayDialog(dlg, false)
end

showMainScreen()
return true
