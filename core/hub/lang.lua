local Settings = require("settings")

local Lang = { code = "en", choices = { { value = "auto", label = "Steam language" }, { value = "en", label = "English" }, { value = "ru", label = "Русский" } } }

local STEAM_CODES = { russian = "ru", ukrainian = "ru", belarusian = "ru" }

local function steamLanguage()
    local utils = StaticFindObject("/Script/SteamCorePro.Default__SteamProUtils")
    if not utils or not utils:IsValid() then return nil end
    local ok, value = pcall(function() return utils:GetSteamUILanguage() end)
    if not ok or value == nil then return nil end
    if type(value) ~= "string" then value = value:ToString() end
    return value:lower()
end

function Lang.resolve(hubId)
    local stored = (Settings.readAll()[hubId] or {}).language or "auto"
    Lang.setting = stored
    if stored == "en" or stored == "ru" then
        Lang.code = stored
    else
        Lang.code = STEAM_CODES[steamLanguage() or ""] or "en"
    end
    return Lang.code
end

function Lang.translate(tables)
    return function(text, ...)
        local primary = type(tables) == "table" and tables[Lang.code] or nil
        local translated = primary and primary[text] or text
        if select("#", ...) > 0 then return string.format(translated, ...) end
        return translated
    end
end

Lang.hub = Lang.translate({
    ru = {
        ["Installed mods"] = "Установленные моды",
        ["None found"] = "Ничего не найдено",
        ["On"] = "Вкл",
        ["Off"] = "Выкл",
        ["Error"] = "Ошибка",
        ["Elsewhere"] = "Не в Hub",
        ["Restart pending"] = "Ждёт перезапуска",
        ["All"] = "Все",
        ["Problems"] = "Проблемы",
        ["Updates"] = "Обновления",
        ["Errors"] = "Ошибки",
        ["This mod"] = "Этот мод",
        ["Filter"] = "Фильтр",
        ["Enabled"] = "Включён",
        ["Source: %s"] = "Источник: %s",
        ["Workshop"] = "Мастерская",
        ["Local"] = "Локальный",
        ["Manual install"] = "Ручная установка",
        ["Mods Framework"] = "Mods Framework",
        ["UE4SS"] = "UE4SS",
        ["overlaps with %s: %s"] = "пересекается с %s: %s",
        ["both sort inventories"] = "оба сортируют инвентарь",
        ["both draw survival stats on the HUD"] = "оба выводят показатели выживания на экран",
        ["both change how fast hunger and thirst drain"] = "оба меняют скорость голода и жажды",
        ["both change item stack sizes"] = "оба меняют размер стопок",
        ["both change weapon sway"] = "оба меняют раскачку оружия",
        ["a copy in ue4ss\\Mods runs this mod; delete that copy to run it here"] = "его запускает копия в ue4ss\\Mods; удалите её, чтобы запускать мод здесь",
        ["Mods Framework is installed and runs this mod; uninstall it to run it here"] = "его запускает установленный Mods Framework; удалите Mods Framework, чтобы запускать мод здесь",
        ["restart"] = "перезапуск",
        ["Update"] = "Обновление",
        ["Reset to defaults"] = "Сбросить настройки",
        ["Reset"] = "Сброс",
        ["Click again"] = "Ещё раз",
        ["Press a key"] = "Нажмите клавишу",
        ["None"] = "Нет",
        ["Mods"] = "Моды",
        ["Mods (update)"] = "Моды (обновление)",
        ["Mods (%d new)"] = "Моды (новое: %d)",
        ["What's new"] = "Что нового",
        ["Latest changes"] = "Последние изменения",
        ["Version %s"] = "Версия %s",
        ["All changes"] = "Все изменения",
        ["%s: changes"] = "%s: изменения",
        ["(new)"] = "(новое)",
        ["Change notes are in English."] = "Список изменений на английском.",
        ["(check)"] = "(проверить)",
        ["New"] = "Новое",
        ["Check"] = "Проверить",
        ["Mod sets"] = "Наборы модов",
        ["Set"] = "Набор",
        ["Set %d (empty)"] = "Набор %d (пусто)",
        ["Set %d (%d on, %d off)"] = "Набор %d (вкл: %d, выкл: %d)",
        ["Save current mods to this set"] = "Сохранить текущие моды в набор",
        ["Switch to this set"] = "Переключиться на набор",
        ["Use"] = "Применить",
        ["Saved"] = "Сохранено",
        ["Saves which mods are on or off. Switching changes them after a restart; mods added later stay as they are."] = "Сохраняет, какие моды включены. Переключение вступает в силу после перезапуска; моды, добавленные позже, не меняются.",
        ["Report a problem"] = "Сообщить о проблеме",
        ["Saves the mod list and the recent mod log, with your Windows user name removed. Paste the link or the file into a Workshop comment."] = "Сохраняет список модов и последние записи журнала модов без имени пользователя Windows. Вставьте ссылку или файл в комментарий в мастерской.",
        ["Save report"] = "Сохранить отчёт",
        ["Upload report and copy link"] = "Загрузить отчёт и скопировать ссылку",
        ["Upload"] = "Загрузить",
        ["Uploading..."] = "Загрузка...",
        ["Link copied"] = "Ссылка скопирована",
        ["Upload failed"] = "Не удалось",
        ["Link: %s (copied)"] = "Ссылка: %s (скопирована)",
        ["Uploads go to dpaste.com and expire after 90 days."] = "Отчёт загружается на dpaste.com и удаляется через 90 дней.",
        ["Game: %s"] = "Игра: %s",
        ["Also used by %s"] = "Эта клавиша также у: %s",
        ["Performance: %.1f ms per second, longest call %d ms"] = "Нагрузка: %.1f мс в секунду, самый долгий вызов %d мс",
        ["This mod takes more time than most; if the game stutters, try switching it off."] = "Этот мод нагружает игру сильнее обычного; если игра подтормаживает, попробуйте его отключить.",
        ["MODS"] = "МОДЫ",
        ["Language"] = "Язык",
        ["Steam language"] = "Язык Steam",
        ["UE4SS log"] = "Журнал UE4SS",
        ["Report for bug reports"] = "Отчёт для сообщения об ошибке",
        ["Save"] = "Сохранить",
        ["Open"] = "Открыть",
        ["Run"] = "Запуск",
        ["Mod text size"] = "Размер текста модов",
        ["High contrast mod text"] = "Контрастный текст модов",
        ["Reload local mods"] = "Перезагрузка модов",
        ["Reload local mods now"] = "Перезагрузить моды",
        ["Reload"] = "Перезагрузить",
        ["%s downloaded; restart the game to use it"] = "Загружена версия %s; перезапустите игру",
        ["MISERY Mod Hub %s downloaded; restart the game to use it"] = "Загружен MISERY Mod Hub %s; перезапустите игру",
        ["switched off because the game closed while loading this mod twice in a row; turn it on to try again"] = "отключён: игра дважды подряд закрылась во время загрузки этого мода; включите, чтобы попробовать снова",
        ["Mods: %d"] = "Моды: %d",
        ["Mods needing attention: %d; see Settings, Mods"] = "Модам нужно внимание: %d; см. Настройки, Моды",
        ["Game updated since these mods were last checked"] = "Игра обновилась после последней проверки модов",
        ["Run Install.cmd again to finish updating the Hub"] = "Запустите Install.cmd ещё раз, чтобы завершить обновление Hub",
        ["part of this mod stopped after repeated errors; restart the game to try again, and see the mod log"] = "часть мода остановлена после повторяющихся ошибок; перезапустите игру и посмотрите журнал мода",
        ["needs %s, Workshop item %s"] = "нужен %s, предмет Мастерской %s",
        ["needs %s"] = "нужен %s",
        ["needs MISERY Mod Hub %s or newer"] = "нужен MISERY Mod Hub %s или новее",
        ["(details in the mod log)"] = "(подробности в журнале модов)",
        ["Mod log"] = "Журнал модов",
        ["(%d errors)"] = "(ошибок: %d)",
        ["Show"] = "Показать",
        ["Hide"] = "Скрыть",
        ["Back"] = "Назад",
        ["Newest first, lines %d-%d of %d"] = "Сначала новые, строки %d-%d из %d",
        ["Refresh"] = "Обновить",
        ["Older lines"] = "Более старые строки",
        ["Older"] = "Раньше",
        ["Newer lines"] = "Более новые строки",
        ["Newer"] = "Позже",
        ["Middle mouse"] = "Средняя кнопка мыши",
        ["Mouse 4"] = "Кнопка мыши 4",
        ["Mouse 5"] = "Кнопка мыши 5",
        ["Left"] = "Влево",
        ["Right"] = "Вправо",
        ["Up"] = "Вверх",
        ["Down"] = "Вниз",
        ["Enter"] = "Enter",
        ["Space"] = "Пробел",
        ["Search mods and settings"] = "Поиск модов и настроек",
        ["Search results"] = "Результаты поиска",
        ["No matches"] = "Совпадений нет",
        ["Author: %s"] = "Автор: %s",
        ["MiseryKit in ue4ss\\Mods runs this mod; remove its copy there to run it here"] = "Этот мод запускает MiseryKit из ue4ss\\Mods; удалите его копию там, чтобы он запускался через Hub",
        ["Find the crashing mod"] = "Найти мод, из-за которого вылетает игра",
        ["off for this session only, because the game crashed twice in a row while starting; restart the game to load it again"] = "выключен только до перезапуска, потому что игра дважды подряд вылетела при запуске; перезапустите игру, чтобы загрузить его снова",
        ["The game crashed twice while starting, so mods are off until you restart; see Settings, Mods"] = "Игра дважды вылетела при запуске, поэтому моды выключены до перезапуска; см. Настройки, Моды",
        ["The game crashed last time; if it happens again, see Settings, Mods"] = "В прошлый раз игра вылетела; если это повторится, см. Настройки, Моды",
        ["Checks first whether the game crashes with all mods off, then switches half of them off at a time and asks after each restart whether it crashed. The last mod left is tested on its own before it is named. Your on and off choices come back at the end or when you cancel."] = "Сначала проверяет, вылетает ли игра со всеми выключенными модами, затем выключает по половине модов и после каждого перезапуска спрашивает, вылетела ли игра. Последний оставшийся мод проверяется отдельно, прежде чем Hub его назовёт. В конце или при отмене моды снова включены и выключены так, как было.",
        ["Start"] = "Начать",
        ["Cancel and restore my mods"] = "Отменить и вернуть мои моды",
        ["Cancel"] = "Отмена",
        ["Crash finder"] = "Поиск вылета",
        ["Close"] = "Закрыть",
        ["Browse Workshop"] = "Мастерская Steam",
        ["Workshop page"] = "Страница в Мастерской",
        ["Steam overlay is off"] = "Оверлей Steam выключен",
        ["Open this address in a browser. Click it, then press Ctrl+A and Ctrl+C to copy it."] = "Откройте этот адрес в браузере. Щёлкните по нему и нажмите Ctrl+A и Ctrl+C, чтобы скопировать.",
        ["Crash finder: probably %s"] = "Поиск вылета: вероятно, %s",
        ["The game crashed with only %s and the mods it needs on, and ran fine with all mods off. Switch it off on its page, or send its author a report from there."] = "Игра вылетела, когда были включены только %s и нужные ему моды, и работала без вылетов со всеми выключенными модами. Выключите его на его странице или отправьте оттуда отчёт автору.",
        ["Crash finder: no clear answer"] = "Поиск вылета: точного ответа нет",
        ["The search ended at %s, but the game ran fine with only that mod on. The crash may need several mods together, or it happens at random. Do not blame this mod yet; you can run the search again."] = "Поиск остановился на моде %s, но с ним одним игра работала без вылетов. Возможно, вылет вызывают несколько модов вместе или он случаен. Пока не вините этот мод; поиск можно запустить ещё раз.",
        ["Crash finder: not one of these mods"] = "Поиск вылета: дело не в этих модах",
        ["The game also crashed with all of these mods off. The cause is the game, UE4SS, the Hub itself or a mod the Hub does not run. Open the Hub's own page below, upload a report there and post the link on its Workshop page."] = "Игра вылетела и со всеми этими модами выключенными. Причина в игре, UE4SS, самом Hub или моде, который запускает не Hub. Откройте ниже страницу Hub, загрузите там отчёт и опубликуйте ссылку на его странице в Мастерской.",
        ["Crash finder: no single mod found"] = "Поиск вылета: отдельный мод не найден",
        ["The game did not crash in any round. The crash may need several mods together, or it happens at random."] = "Ни на одном шаге игра не вылетела. Возможно, вылет вызывают несколько модов вместе или он случаен.",
        ["Restart the game once more to get your mods back as they were."] = "Перезапустите игру ещё раз, и моды будут как раньше.",
        ["First check: all mods are off for this round, to see whether the game crashes without them."] = "Первая проверка: на этом шаге все моды выключены, чтобы узнать, вылетает ли игра без них.",
        ["Last check: only %s and the mods it needs are on for this round."] = "Последняя проверка: на этом шаге включены только %s и нужные ему моды.",
        ["Crash finder: round %d"] = "Поиск вылета: шаг %d",
        ["%d mods on for this round, %d left under suspicion."] = "Включено модов на этом шаге: %d, под подозрением: %d.",
        ["Restart the game and play until the crash usually happens. Then come back here and answer."] = "Перезапустите игру и играйте, пока обычно не случается вылет. Затем вернитесь сюда и ответьте.",
        ["The game wrote a crash report during the last session, so it most likely crashed."] = "В прошлой сессии игра записала отчёт о вылете, так что, скорее всего, она вылетела.",
        ["Did the game crash in the last session?"] = "Вылетела ли игра в прошлой сессии?",
        ["Yes, the game crashed"] = "Да, игра вылетела",
        ["Crashed"] = "Вылетела",
        ["No, it ran fine"] = "Нет, всё работало",
        ["No crash"] = "Без вылета",
        ["Crash finder round %d: answer on Settings, Mods"] = "Поиск вылета, шаг %d: ответьте в Настройки, Моды",
        ["Crash finder round %d: restart the game"] = "Поиск вылета, шаг %d: перезапустите игру",
        ["Crash finder finished; see Settings, Mods"] = "Поиск вылета завершён; см. Настройки, Моды",
    },
})

return Lang
