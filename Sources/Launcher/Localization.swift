import Foundation

/// The 3 languages of the app. English is the default; French and Russian can be picked in Settings.
enum AppLanguage: String, CaseIterable, Identifiable {
    case en, fr, ru
    var id: String { rawValue }
    var nativeName: String {
        switch self {
        case .en: return "English"
        case .fr: return "Français"
        case .ru: return "Русский"
        }
    }
}

enum L10n {
    nonisolated(unsafe) static var current: AppLanguage =
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "") ?? .en

    private static let frAll = fr.merging(frSetup) { a, _ in a }
    private static let ruAll = ru.merging(ruSetup) { a, _ in a }

    static func table(_ lang: AppLanguage) -> [String: String] {
        switch lang {
        case .en: return [:]
        case .fr: return frAll
        case .ru: return ruAll
        }
    }
}

/// Translates an English string (the key) into the current language. `%@` placeholders are filled with `args`.
func tr(_ key: String, _ args: String...) -> String {
    let template = L10n.table(L10n.current)[key] ?? key
    guard !args.isEmpty else { return template }
    return String(format: template, arguments: args.map { $0 as NSString })
}

// MARK: - French

private let fr: [String: String] = [
    "%@ added": "%@ ajoutée",
    "%@ belongs to another account, using %@…": "%@ appartient à un autre compte, j'utilise %@…",
    "%@ connected · %@": "%@ connecté · %@",
    "%@ d": "%@ j",
    "%@ failed:": "%@ a échoué :",
    "%@ h": "%@ h",
    "%@ installed · valid until %@": "%@ installée · valable jusqu'au %@",
    "%@ not installed: 3-app limit": "%@ non installée : limite de 3 apps",
    "%@ uninstalled from the iPhone": "%@ désinstallée de l'iPhone",
    "%@ updated (v%@)": "%@ mise à jour (v%@)",
    "1 day before expiry, if the iPhone can't be reached, the Mac joins its Personal Hotspot, renews, then goes back to your usual network.":
        "1 jour avant l'expiration, si l'iPhone n'est pas joignable, le Mac rejoint son partage de connexion, renouvelle, puis revient sur ton réseau habituel.",
    "3 apps max at once with a free account.": "3 apps max en même temps avec un compte gratuit.",
    "3-app limit reached": "Limite de 3 apps atteinte",
    "Add an IPA": "Ajouter un IPA",
    "Add the GitHub repository in Settings → General": "Ajoute le dépôt GitHub dans Réglages → Général",
    "Add": "Ajouter",
    "All your apps are on the iPhone.": "Toutes tes apps sont sur l'iPhone.",
    "Allowed": "Autorisé",
    "Allowed: the launcher clicks “iPhone” in Wi-Fi → Personal Hotspot, which wakes up the hotspot on the iPhone.":
        "Autorisé : le launcher clique sur « iPhone » dans Wi-Fi → Partage de connexion, ce qui réveille le partage sur l'iPhone.",
    "Allow…": "Autoriser…",
    "Auto-renew": "Renouveler auto",
    "Automatic click in the Wi-Fi menu": "Clic automatique dans le menu Wi-Fi",
    "Can't reach GitHub": "Pas de connexion à GitHub",
    "Cancel": "Annuler",
    "Check for updates": "Vérifier les mises à jour",
    "Check": "Vérifier",
    "Checking for updates…": "Recherche de mises à jour…",
    "Choose folders": "Choisir les dossiers",
    "Choose…": "Choisir…",
    "Clicked “%@” in the Wi-Fi menu, but the Mac didn't connect.": "Clic sur « %@ » fait dans le menu Wi-Fi, mais le Mac ne s'est pas connecté.",
    "Connecting to Personal Hotspot “%@”…": "Connexion au partage de connexion « %@ »…",
    "Couldn't change launch at login: %@\nTip: move the app to the Applications folder first.":
        "Impossible de modifier le lancement au démarrage : %@\nAstuce : mets d'abord l'app dans le dossier Applications.",
    "Couldn't join “%@”. On the iPhone, check Settings → Personal Hotspot → “Allow Others to Join”, and that the saved password is right.\n\nmacOS said: %@":
        "Impossible de rejoindre « %@ ». Sur l'iPhone, vérifie Réglages → Partage de connexion → « Autoriser d'autres utilisateurs », et que le mot de passe enregistré est le bon.\n\nRéponse de macOS : %@",
    "Couldn't read the certificate's Team ID.": "Impossible de lire le Team ID du certificat.",
    "Currently active: %@.": "Actives en ce moment : %@.",
    "Delete “%@”?": "Supprimer « %@ » ?",
    "Delete": "Supprimer",
    "Delete…": "Supprimer…",
    "Desktop": "Bureau",
    "Documents": "Documents",
    "Done": "Terminé",
    "Download version %@": "Télécharger la version %@",
    "Downloads": "Téléchargements",
    "Drop your .ipa here": "Lâche ton .ipa ici",
    "Expired": "Expirée",
    "Expires in %@ d": "Expire dans %@ j",
    "Expires in %@ h": "Expire dans %@ h",
    "Failed for %@": "Échec pour %@",
    "General": "Général",
    "GitHub answered %@": "GitHub a répondu %@",
    "GitHub repository for updates": "Dépôt GitHub pour les mises à jour",
    "Going back to your usual network…": "Retour sur ton réseau habituel…",
    "Hotspot password (backup, optional)": "Mot de passe du partage (secours, optionnel)",
    "I look in Downloads, Desktop, Documents and your main folder.\nYou can also drop an .ipa here.":
        "Je cherche dans Téléchargements, Bureau, Documents et ton dossier principal.\nTu peux aussi glisser un .ipa ici.",
    "Importing %@…": "Import de %@…",
    "Incomplete profile.": "Profil incomplet.",
    "Install": "Installer",
    "Installing on the iPhone…": "Installation sur l'iPhone…",
    "Keep Bluetooth on on the Mac and the iPhone, and the iPhone close to the Mac.":
        "Garde le Bluetooth activé sur le Mac et l'iPhone, et l'iPhone à côté du Mac.",
    "Language": "Langue",
    "Last scan: %@": "Dernier scan : %@",
    "Library": "Bibliothèque",
    "Looking for the iPhone…": "Recherche de l'iPhone…",
    "Main folder": "Dossier principal",
    "Needed to wake up the iPhone's hotspot. Click Allow, then turn on “iPhone Launcher” in the list.":
        "Nécessaire pour réveiller le partage de l'iPhone. Clique sur Autoriser, puis active « iPhone Launcher » dans la liste.",
    "New version %@ available": "Nouvelle version %@ disponible",
    "No .app in the IPA.": "Pas de .app dans l'IPA.",
    "No .ipa found": "Aucun .ipa trouvé",
    "No apps installed by the launcher yet.": "Aucune app installée par le launcher pour l'instant.",
    "No apps installed": "Aucune app installée",
    "No iPhone detected": "Aucun iPhone détecté",
    "No limit here: found automatically in your folders.": "Pas de limite ici : trouvées automatiquement dans tes dossiers.",
    "No profile obtained.": "Aucun profil obtenu.",
    "No release published on %@": "Aucune release publiée sur %@",
    "No “Apple Development” certificate found. Open Xcode › Settings › Accounts, sign in with your Apple ID and run an app on your iPhone once.":
        "Aucun certificat « Apple Development » trouvé. Ouvre Xcode › Réglages › Comptes, connecte ton Apple ID et lance une app une fois sur ton iPhone.",
    "None": "Aucun",
    "Not installed": "Pas installée",
    "Note: apps run directly from Xcode count too, even if they don't show up here.":
        "Attention : les apps lancées directement depuis Xcode comptent aussi, même si elles n'apparaissent pas ici.",
    "Nothing new · %@ app(s)": "Rien de nouveau · %@ app(s)",
    "On the iPhone": "Sur l'iPhone",
    "Oops": "Oups",
    "Open at login": "Ouvrir au démarrage du Mac",
    "Open launcher": "Ouvrir le launcher",
    "Password saved in the Keychain": "Mot de passe enregistré dans le Trousseau",
    "Personal Hotspot failed": "Partage de connexion impossible",
    "Personal Hotspot": "Partage de connexion",
    "Pick your iPhone's network, then allow Accessibility (or save the password) in Settings → Personal Hotspot.":
        "Choisis le réseau de ton iPhone, puis autorise l'Accessibilité (ou enregistre le mot de passe) dans Réglages → Partage de connexion.",
    "Plug it in over USB or join its Personal Hotspot": "Branche-le en USB ou passe sur son partage de connexion",
    "Quit": "Quitter",
    "Ready.": "Prêt.",
    "Refresh": "Actualiser",
    "Reinstall": "Réinstaller",
    "Release has no version number": "Release sans numéro de version",
    "Remove and move the .ipa to the Trash": "Retirer et mettre le .ipa à la corbeille",
    "Remove from launcher only": "Retirer du launcher seulement",
    "Remove": "Retirer",
    "Removed apps (ignored by the scan)": "Apps retirées (ignorées par le scan)",
    "Renew all now": "Tout renouveler maintenant",
    "Renew all": "Tout renouveler",
    "Renew automatically when the iPhone is plugged in": "Renouveler automatiquement quand l'iPhone est branché",
    "Renew via Personal Hotspot": "Renouveler via le partage de connexion",
    "Renew": "Renouveler",
    "Renewal done · back on your usual network": "Renouvellement terminé · retour sur ton réseau habituel",
    "Replace": "Remplacer",
    "Requesting a signing profile from Apple…": "Demande du profil de signature à Apple…",
    "Restore": "Réintégrer",
    "Save": "Enregistrer",
    "Search for .ipa files": "Rechercher les .ipa",
    "Searching for .ipa files on your Mac…": "Recherche des .ipa sur ton Mac…",
    "Searching for .ipa files…": "Recherche des .ipa…",
    "Searching…": "Recherche…",
    "Settings": "Réglages",
    "Show IPA in Finder": "Afficher l'IPA dans le Finder",
    "Signing with your account…": "Signature avec ton compte…",
    "Template project missing from the app.": "Projet modèle introuvable dans l'app.",
    "Test now": "Tester maintenant",
    "The Wi-Fi icon isn't in the menu bar. Add it: System Settings → Control Center → Wi-Fi → Show in Menu Bar.":
        "L'icône Wi-Fi n'est pas dans la barre des menus. Ajoute-la : Réglages Système → Centre de contrôle → Wi-Fi → Afficher dans la barre des menus.",
    "The iPhone can't be reached. Plug it in over USB, or connect the Mac to its Personal Hotspot.":
        "L'iPhone n'est pas joignable. Branche-le en USB, ou connecte le Mac à son partage de connexion.",
    "The launcher doesn't have Accessibility permission (Settings → Personal Hotspot → Allow).":
        "Le launcher n'a pas l'autorisation Accessibilité (Réglages → Partage de connexion → Autoriser).",
    "The scan won't add it back automatically (you can restore it in Settings). If it's on the iPhone, it stays there.":
        "Le scan ne la rajoutera plus automatiquement (tu pourras la réintégrer dans Réglages). Si elle est sur l'iPhone, elle y reste.",
    "Uninstall from iPhone": "Désinstaller de l'iPhone",
    "Unreadable profile: %@": "Profil illisible : %@",
    "Unzipping %@…": "Décompression de %@…",
    "Up to date (version %@)": "À jour (version %@)",
    "Version %@": "Version %@",
    "Watch this folder": "Surveiller ce dossier",
    "Watched folders": "Dossiers surveillés",
    "When the iPhone is detected, automatically reinstall apps that expire in less than 2 days.":
        "Quand l'iPhone est détecté, réinstalle automatiquement les apps qui expirent dans moins de 2 jours.",
    "With a free Apple account, your iPhone only accepts 3 apps signed by you at the same time.%@%@\n\nYour library, though, can hold as many apps as you want.\n\nTo install “%@”:\n• uninstall an app from the iPhone (right-click its card → “Uninstall from iPhone”), or wait for one to expire;\n• or join the Apple Developer Program ($99/year): no limit, and 1 year of validity instead of 7 days.":
        "Avec un compte Apple gratuit, ton iPhone n'accepte que 3 apps signées par toi en même temps.%@%@\n\nTa bibliothèque, elle, peut contenir autant d'apps que tu veux.\n\nPour installer « %@ » :\n• désinstalle une app de l'iPhone (clic droit sur sa carte → « Désinstaller de l'iPhone »), ou attends qu'une app expire ;\n• ou passe à l'Apple Developer Program (99 €/an) : plus de limite, et 1 an de validité au lieu de 7 jours.",
    "Xcode didn't provide a profile for %@.": "Xcode n'a pas fourni de profil pour %@.",
    "Your apps, signed with your account, renewed before the 7 days are up.": "Tes apps, signées avec ton compte, renouvelées avant les 7 jours.",
    "iPhone detected ✅": "iPhone détecté ✅",
    "iPhone network": "Réseau de l'iPhone",
    "iPhone not found on the Personal Hotspot": "iPhone introuvable sur le partage de connexion",
    "iPhone not reachable": "iPhone non joignable",
    "new: %@": "nouvelle(s) : %@",
    "nothing": "aucune",
    "updated: %@": "mise(s) à jour : %@",
    "“%@” doesn't show up in the Wi-Fi menu (Personal Hotspot section). Is the iPhone nearby, with Bluetooth on?":
        "« %@ » n'apparaît pas dans le menu Wi-Fi (section Partage de connexion). L'iPhone est-il à côté, avec le Bluetooth activé ?",
    "“%@” isn't a valid IPA (no Payload/*.app/Info.plist).": "« %@ » n'est pas un IPA valide (pas de Payload/*.app/Info.plist).",
    "“%@”": "« %@ »",
]

// MARK: - Russian

private let ru: [String: String] = [
    "%@ added": "%@ добавлено",
    "%@ belongs to another account, using %@…": "%@ принадлежит другому аккаунту, использую %@…",
    "%@ connected · %@": "%@ подключён · %@",
    "%@ d": "%@ дн.",
    "%@ failed:": "%@: ошибка:",
    "%@ h": "%@ ч",
    "%@ installed · valid until %@": "%@ установлено · действует до %@",
    "%@ not installed: 3-app limit": "%@ не установлено: лимит 3 приложения",
    "%@ uninstalled from the iPhone": "%@ удалено с iPhone",
    "%@ updated (v%@)": "%@ обновлено (v%@)",
    "1 day before expiry, if the iPhone can't be reached, the Mac joins its Personal Hotspot, renews, then goes back to your usual network.":
        "За 1 день до истечения, если iPhone недоступен, Mac подключается к его режиму модема, продлевает приложения и возвращается в вашу обычную сеть.",
    "3 apps max at once with a free account.": "Не больше 3 приложений одновременно с бесплатным аккаунтом.",
    "3-app limit reached": "Достигнут лимит в 3 приложения",
    "Add an IPA": "Добавить IPA",
    "Add the GitHub repository in Settings → General": "Укажите репозиторий GitHub в Настройках → Общие",
    "Add": "Добавить",
    "All your apps are on the iPhone.": "Все ваши приложения на iPhone.",
    "Allowed": "Разрешено",
    "Allowed: the launcher clicks “iPhone” in Wi-Fi → Personal Hotspot, which wakes up the hotspot on the iPhone.":
        "Разрешено: лаунчер нажимает «iPhone» в Wi-Fi → Режим модема, и режим модема на iPhone включается.",
    "Allow…": "Разрешить…",
    "Auto-renew": "Автопродление",
    "Automatic click in the Wi-Fi menu": "Автоматическое нажатие в меню Wi-Fi",
    "Can't reach GitHub": "Нет связи с GitHub",
    "Cancel": "Отмена",
    "Check for updates": "Проверить обновления",
    "Check": "Проверить",
    "Checking for updates…": "Проверка обновлений…",
    "Choose folders": "Выбрать папки",
    "Choose…": "Выбрать…",
    "Clicked “%@” in the Wi-Fi menu, but the Mac didn't connect.": "Нажато «%@» в меню Wi-Fi, но Mac не подключился.",
    "Connecting to Personal Hotspot “%@”…": "Подключение к режиму модема «%@»…",
    "Couldn't change launch at login: %@\nTip: move the app to the Applications folder first.":
        "Не удалось изменить автозапуск: %@\nСовет: сначала переместите приложение в папку «Программы».",
    "Couldn't join “%@”. On the iPhone, check Settings → Personal Hotspot → “Allow Others to Join”, and that the saved password is right.\n\nmacOS said: %@":
        "Не удалось подключиться к «%@». На iPhone проверьте Настройки → Режим модема → «Разрешать другим», и что сохранённый пароль верный.\n\nОтвет macOS: %@",
    "Couldn't read the certificate's Team ID.": "Не удалось прочитать Team ID сертификата.",
    "Currently active: %@.": "Сейчас активны: %@.",
    "Delete “%@”?": "Удалить «%@»?",
    "Delete": "Удалить",
    "Delete…": "Удалить…",
    "Desktop": "Рабочий стол",
    "Documents": "Документы",
    "Done": "Готово",
    "Download version %@": "Скачать версию %@",
    "Downloads": "Загрузки",
    "Drop your .ipa here": "Перетащите .ipa сюда",
    "Expired": "Истекло",
    "Expires in %@ d": "Истекает через %@ дн.",
    "Expires in %@ h": "Истекает через %@ ч",
    "Failed for %@": "Ошибка: %@",
    "General": "Общие",
    "GitHub answered %@": "GitHub ответил %@",
    "GitHub repository for updates": "Репозиторий GitHub для обновлений",
    "Going back to your usual network…": "Возврат в обычную сеть…",
    "Hotspot password (backup, optional)": "Пароль режима модема (запасной, необязательно)",
    "I look in Downloads, Desktop, Documents and your main folder.\nYou can also drop an .ipa here.":
        "Я ищу в Загрузках, на Рабочем столе, в Документах и в вашей основной папке.\nМожно также перетащить .ipa сюда.",
    "Importing %@…": "Импорт %@…",
    "Incomplete profile.": "Неполный профиль.",
    "Install": "Установить",
    "Installing on the iPhone…": "Установка на iPhone…",
    "Keep Bluetooth on on the Mac and the iPhone, and the iPhone close to the Mac.":
        "Держите Bluetooth включённым на Mac и iPhone, а iPhone — рядом с Mac.",
    "Language": "Язык",
    "Last scan: %@": "Последнее сканирование: %@",
    "Library": "Библиотека",
    "Looking for the iPhone…": "Поиск iPhone…",
    "Main folder": "Основная папка",
    "Needed to wake up the iPhone's hotspot. Click Allow, then turn on “iPhone Launcher” in the list.":
        "Нужно, чтобы включать режим модема на iPhone. Нажмите «Разрешить», затем включите «iPhone Launcher» в списке.",
    "New version %@ available": "Доступна новая версия %@",
    "No .app in the IPA.": "В IPA нет .app.",
    "No .ipa found": "Файлы .ipa не найдены",
    "No apps installed by the launcher yet.": "Лаунчер пока не установил ни одного приложения.",
    "No apps installed": "Нет установленных приложений",
    "No iPhone detected": "iPhone не обнаружен",
    "No limit here: found automatically in your folders.": "Здесь без ограничений: найдено автоматически в ваших папках.",
    "No profile obtained.": "Профиль не получен.",
    "No release published on %@": "В %@ нет опубликованных релизов",
    "No “Apple Development” certificate found. Open Xcode › Settings › Accounts, sign in with your Apple ID and run an app on your iPhone once.":
        "Сертификат «Apple Development» не найден. Откройте Xcode › Settings › Accounts, войдите со своим Apple ID и один раз запустите приложение на iPhone.",
    "None": "Нет",
    "Not installed": "Не установлено",
    "Note: apps run directly from Xcode count too, even if they don't show up here.":
        "Внимание: приложения, запущенные прямо из Xcode, тоже учитываются, даже если их здесь нет.",
    "Nothing new · %@ app(s)": "Ничего нового · приложений: %@",
    "On the iPhone": "На iPhone",
    "Oops": "Упс",
    "Open at login": "Открывать при входе в систему",
    "Open launcher": "Открыть лаунчер",
    "Password saved in the Keychain": "Пароль сохранён в Связке ключей",
    "Personal Hotspot failed": "Не удалось подключиться к режиму модема",
    "Personal Hotspot": "Режим модема",
    "Pick your iPhone's network, then allow Accessibility (or save the password) in Settings → Personal Hotspot.":
        "Выберите сеть iPhone, затем разрешите Универсальный доступ (или сохраните пароль) в Настройках → Режим модема.",
    "Plug it in over USB or join its Personal Hotspot": "Подключите его по USB или к его режиму модема",
    "Quit": "Выйти",
    "Ready.": "Готово.",
    "Refresh": "Обновить",
    "Reinstall": "Переустановить",
    "Release has no version number": "У релиза нет номера версии",
    "Remove and move the .ipa to the Trash": "Убрать и переместить .ipa в Корзину",
    "Remove from launcher only": "Убрать только из лаунчера",
    "Remove": "Убрать",
    "Removed apps (ignored by the scan)": "Убранные приложения (сканирование их пропускает)",
    "Renew all now": "Продлить все сейчас",
    "Renew all": "Продлить все",
    "Renew automatically when the iPhone is plugged in": "Продлевать автоматически при подключении iPhone",
    "Renew via Personal Hotspot": "Продлить через режим модема",
    "Renew": "Продлить",
    "Renewal done · back on your usual network": "Продление завершено · снова в обычной сети",
    "Replace": "Заменить",
    "Requesting a signing profile from Apple…": "Запрос профиля подписи у Apple…",
    "Restore": "Вернуть",
    "Save": "Сохранить",
    "Search for .ipa files": "Искать файлы .ipa",
    "Searching for .ipa files on your Mac…": "Поиск файлов .ipa на Mac…",
    "Searching for .ipa files…": "Поиск файлов .ipa…",
    "Searching…": "Поиск…",
    "Settings": "Настройки",
    "Show IPA in Finder": "Показать IPA в Finder",
    "Signing with your account…": "Подпись вашим аккаунтом…",
    "Template project missing from the app.": "В приложении нет шаблона проекта.",
    "Test now": "Проверить сейчас",
    "The Wi-Fi icon isn't in the menu bar. Add it: System Settings → Control Center → Wi-Fi → Show in Menu Bar.":
        "Значка Wi-Fi нет в строке меню. Добавьте его: Системные настройки → Пункт управления → Wi-Fi → Показывать в строке меню.",
    "The iPhone can't be reached. Plug it in over USB, or connect the Mac to its Personal Hotspot.":
        "iPhone недоступен. Подключите его по USB или подключите Mac к его режиму модема.",
    "The launcher doesn't have Accessibility permission (Settings → Personal Hotspot → Allow).":
        "У лаунчера нет разрешения на Универсальный доступ (Настройки → Режим модема → Разрешить).",
    "The scan won't add it back automatically (you can restore it in Settings). If it's on the iPhone, it stays there.":
        "Сканирование больше не добавит его автоматически (его можно вернуть в Настройках). Если оно есть на iPhone, оно там останется.",
    "Uninstall from iPhone": "Удалить с iPhone",
    "Unreadable profile: %@": "Не удаётся прочитать профиль: %@",
    "Unzipping %@…": "Распаковка %@…",
    "Up to date (version %@)": "Установлена последняя версия (%@)",
    "Version %@": "Версия %@",
    "Watch this folder": "Следить за этой папкой",
    "Watched folders": "Отслеживаемые папки",
    "When the iPhone is detected, automatically reinstall apps that expire in less than 2 days.":
        "Когда iPhone обнаружен, автоматически переустанавливать приложения, которые истекают меньше чем через 2 дня.",
    "With a free Apple account, your iPhone only accepts 3 apps signed by you at the same time.%@%@\n\nYour library, though, can hold as many apps as you want.\n\nTo install “%@”:\n• uninstall an app from the iPhone (right-click its card → “Uninstall from iPhone”), or wait for one to expire;\n• or join the Apple Developer Program ($99/year): no limit, and 1 year of validity instead of 7 days.":
        "С бесплатным аккаунтом Apple iPhone принимает только 3 подписанных вами приложения одновременно.%@%@\n\nА в библиотеке может быть сколько угодно приложений.\n\nЧтобы установить «%@»:\n• удалите приложение с iPhone (правый клик по карточке → «Удалить с iPhone») или дождитесь, пока одно истечёт;\n• или вступите в Apple Developer Program (99 $/год): без лимита и 1 год действия вместо 7 дней.",
    "Xcode didn't provide a profile for %@.": "Xcode не выдал профиль для %@.",
    "Your apps, signed with your account, renewed before the 7 days are up.": "Ваши приложения, подписанные вашим аккаунтом, продлеваются до истечения 7 дней.",
    "iPhone detected ✅": "iPhone обнаружен ✅",
    "iPhone network": "Сеть iPhone",
    "iPhone not found on the Personal Hotspot": "iPhone не найден в режиме модема",
    "iPhone not reachable": "iPhone недоступен",
    "new: %@": "новые: %@",
    "nothing": "нет ответа",
    "updated: %@": "обновлены: %@",
    "“%@” doesn't show up in the Wi-Fi menu (Personal Hotspot section). Is the iPhone nearby, with Bluetooth on?":
        "«%@» нет в меню Wi-Fi (раздел «Режим модема»). iPhone рядом и Bluetooth включён?",
    "“%@” isn't a valid IPA (no Payload/*.app/Info.plist).": "«%@» — не корректный IPA (нет Payload/*.app/Info.plist).",
    "“%@”": "«%@»",
]
