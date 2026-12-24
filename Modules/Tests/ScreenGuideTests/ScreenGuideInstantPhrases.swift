import Testing
@testable import ScreenGuide

/// How people say, type or dictate the instant commands in one language, and what must stay a question for the model.
struct InstantPhrases: Sendable, CustomTestStringConvertible {
    var language: String
    /// With the name that must come back.
    var open: [(text: String, name: String)]
    var quit: [(text: String, name: String)]
    var down: [String]
    var up: [String]
    /// How to do it, negations, conditions, two commands, and "close", which may mean only the window.
    var none: [String]

    var testDescription: String { language }
    var commands: [(text: String, command: ScreenGuideInstantCommand)] {
        open.map { ($0.text, .open($0.name)) } + quit.map { ($0.text, .quit($0.name)) }
            + down.map { ($0, .scroll(up: false)) } + up.map { ($0, .scroll(up: true)) }
    }

    static let all: [Self] = [
        .init(
            language: "cs",
            open: [("Otevři Safari", "Safari"), ("Otevři prosím Safari.", "Safari"), ("Přepni na Safari", "Safari")],
            quit: [("Ukonči Safari", "Safari"), ("Prosím ukonči Safari.", "Safari")],
            down: ["Posuň dolů", "Sroluj prosím dolů."], up: ["Posuň nahoru", "Sroluj nahoru"],
            none: [
                "Jak otevřu Safari", "Jak ukončím Safari", "Jak se posunu dolů", "Neotvírej Safari", "Neukončuj Safari",
                "Otevři Safari a napiš zprávu", "Ukonči Safari a otevři Chrome", "Zavři Safari", "Když je Safari otevřené, ukonči ho",
            ]
        ),
        .init(
            language: "de",
            open: [
                ("Öffne Safari", "Safari"), ("Öffne bitte Safari.", "Safari"), ("Safari öffnen", "Safari"), ("Wechsle zu Safari", "Safari"),
            ],
            quit: [("Beende Safari", "Safari"), ("Safari bitte beenden", "Safari")],
            down: ["Scrolle nach unten", "Bitte nach unten scrollen."], up: ["Scroll nach oben", "Scrolle bitte nach oben"],
            none: [
                "Wie öffne ich Safari", "Wie kann ich Safari öffnen", "Wie scrolle ich nach unten", "Öffne Safari nicht",
                "Safari nicht beenden", "Nicht nach unten scrollen", "Öffne Safari und schreibe eine Nachricht",
                "Beende Safari und öffne Chrome", "Schließe Safari", "Wenn Safari offen ist, beende es",
                "Öffne Safari, wenn es nicht läuft",
            ]
        ),
        .init(
            language: "en",
            open: [
                ("Open Safari", "Safari"), ("Please open Safari.", "Safari"), ("Open Safari, please.", "Safari"),
                ("Switch to Safari", "Safari"), ("Launch Safari", "Safari"), ("open the Safari app", "the Safari app"),
                ("OPEN  Visual Studio Code", "Visual Studio Code"),
            ],
            quit: [("Quit Safari", "Safari"), ("Please quit Google Chrome.", "Google Chrome")],
            down: ["Scroll down", "Please scroll down."], up: ["Scroll up", "scroll up please"],
            none: [
                "How do I open Safari", "How do I quit Safari", "How can I scroll down", "What happens when I open Safari",
                "I can't open Safari", "Don't open Safari", "Do not quit Safari", "Don’t scroll down", "Open Notes and write a shopping list",
                "Open Notes, then write hello", "Open Safari then quit Mail", "Quit Safari and open Chrome", "Scroll down and click OK",
                "Scroll down to the end of the page", "Close Safari", "If Safari is open, quit it", "Open Safari if it is not running",
                "Opens Safari",
            ]
        ),
        .init(
            language: "es",
            open: [("Abre Safari", "Safari"), ("Por favor, abre Safari.", "Safari"), ("Cambia a Safari", "Safari")],
            quit: [("Sal de Safari", "Safari"), ("Salir de Safari", "Safari")],
            down: ["Desplázate hacia abajo", "Desplázate hacia abajo, por favor."],
            up: ["Desplázate hacia arriba", "Por favor desplázate hacia arriba"],
            none: [
                "Cómo abro Safari", "Cómo salgo de Safari", "Cómo puedo desplazarme hacia abajo", "No abras Safari", "No salgas de Safari",
                "Abre Safari y escribe un mensaje", "Sal de Safari y abre Chrome", "Cierra Safari", "Si Safari está abierto, ciérralo",
                "Abre Safari si no está abierto",
            ]
        ),
        .init(
            language: "fil",
            open: [("Buksan ang Safari", "Safari"), ("Pakibuksan ang Safari.", "Safari")],
            quit: [("I-quit ang Safari", "Safari"), ("Paki-quit ang Safari.", "Safari")],
            down: ["Mag-scroll pababa", "Paki-scroll pababa."], up: ["Mag-scroll pataas", "Paki-scroll pataas"],
            none: [
                "Paano buksan ang Safari", "Paano mag-scroll pababa", "Huwag buksan ang Safari", "Huwag i-quit ang Safari",
                "Huwag mag-scroll pababa", "Buksan ang Safari at magsulat ng mensahe", "I-quit ang Safari at buksan ang Chrome",
                "Isara ang Safari", "Kung bukas ang Safari, i-quit ito",
            ]
        ),
        .init(
            language: "fr",
            open: [
                ("Ouvre Safari", "Safari"), ("Ouvre Safari s’il te plaît", "Safari"), ("Ouvrez Safari s'il vous plaît.", "Safari"),
                ("Passe à Safari", "Safari"),
            ],
            quit: [("Quitte Safari", "Safari"), ("Quitter Safari", "Safari")],
            down: ["Fais défiler vers le bas", "Défile vers le bas s'il te plaît."], up: ["Fais défiler vers le haut", "Défile vers le haut"],
            none: [
                "Comment ouvrir Safari", "Comment quitter Safari", "Comment faire défiler vers le bas", "N'ouvre pas Safari",
                "Ne quitte pas Safari", "Ne fais pas défiler vers le bas", "Ouvre Safari et écris un message", "Quitte Safari et ouvre Chrome",
                "Ferme Safari", "Si Safari est ouvert, quitte-le", "Ouvre Safari s'il n'est pas ouvert",
            ]
        ),
        .init(
            language: "hr",
            open: [("Otvori Safari", "Safari"), ("Molim te otvori Safari.", "Safari"), ("Prebaci se na Safari", "Safari")],
            quit: [("Ugasi Safari", "Safari"), ("Molim te ugasi Safari.", "Safari")],
            down: ["Pomakni se dolje", "Skrolaj dolje molim te."], up: ["Pomakni se gore", "Skrolaj gore"],
            none: [
                "Kako otvoriti Safari", "Kako da ugasim Safari", "Kako se pomaknuti dolje", "Nemoj otvarati Safari", "Nemoj ugasiti Safari",
                "Otvori Safari i napiši poruku", "Ugasi Safari i otvori Chrome", "Zatvori Safari", "Ako je Safari otvoren, ugasi ga",
            ]
        ),
        .init(
            language: "it",
            open: [("Apri Safari", "Safari"), ("Per favore apri Safari.", "Safari"), ("Passa a Safari", "Safari")],
            quit: [("Esci da Safari", "Safari"), ("Esci da Safari per favore.", "Safari")],
            down: ["Scorri verso il basso", "Scorri in basso per favore"], up: ["Scorri verso l'alto", "Scorri verso l’alto."],
            none: [
                "Come apro Safari", "Come faccio a uscire da Safari", "Come scorro verso il basso", "Non aprire Safari",
                "Non uscire da Safari", "Apri Safari e scrivi un messaggio", "Esci da Safari e apri Chrome", "Chiudi Safari",
                "Se Safari è aperto, chiudilo",
            ]
        ),
        .init(
            language: "ja",
            open: [
                ("Safariを開いて", "Safari"), ("Safariを開いてください。", "Safari"), ("メモを開いて", "メモ"), ("Safariを起動して", "Safari"),
            ],
            quit: [("Safariを終了して", "Safari"), ("ミュージックを終了してください。", "ミュージック")],
            down: ["下にスクロールして", "下にスクロールしてください。"], up: ["上にスクロールして", "上にスクロール"],
            none: [
                "どうやってSafariを開くの", "Safariの開き方を教えて", "どうやって下にスクロールするの", "Safariを開かないで", "Safariを終了しないで",
                "下にスクロールしないで", "メモを開いて買い物リストを書いて", "Safariを終了してChromeを開いて", "Safariを閉じて",
                "Safariが開いていたら終了して",
            ]
        ),
        .init(
            language: "ko",
            open: [("Safari 열어 줘", "Safari"), ("사파리를 열어 주세요.", "사파리"), ("Safari 실행해 줘", "Safari")],
            quit: [("Safari 종료해 줘", "Safari"), ("사파리를 종료해 주세요.", "사파리")],
            down: ["아래로 스크롤해 줘", "아래로 스크롤해 주세요."], up: ["위로 스크롤해 줘", "위로 스크롤"],
            none: [
                "Safari 어떻게 열어", "사파리 여는 방법 알려 줘", "어떻게 아래로 스크롤해", "Safari 열지 마", "Safari 종료하지 마",
                "아래로 스크롤하지 마", "메모 열고 장보기 목록 써 줘", "Safari 종료하고 Chrome 열어 줘", "Safari 닫아 줘",
                "Safari가 열려 있으면 종료해 줘",
            ]
        ),
        .init(
            language: "nl",
            open: [("Open Safari", "Safari"), ("Open Safari alsjeblieft.", "Safari"), ("Schakel over naar Safari", "Safari")],
            quit: [("Sluit Safari af", "Safari"), ("Sluit Safari af alsjeblieft", "Safari")],
            down: ["Scroll naar beneden", "Scroll omlaag alsjeblieft."], up: ["Scroll naar boven", "Scroll omhoog"],
            none: [
                "Hoe open ik Safari", "Hoe stop ik Safari", "Stop Safari", "Stop Music", "Hoe scroll ik naar beneden", "Open Safari niet", "Stop Safari niet",
                "Scroll niet naar beneden", "Open Safari en schrijf een bericht", "Stop Safari en open Chrome", "Sluit Safari",
                "Als Safari open is, stop het dan",
            ]
        ),
        .init(
            language: "pl",
            open: [("Otwórz Safari", "Safari"), ("Otwórz proszę Safari.", "Safari"), ("Przełącz na Safari", "Safari")],
            quit: [("Zakończ Safari", "Safari"), ("Zakończ proszę Safari.", "Safari")],
            down: ["Przewiń w dół", "Przewiń proszę w dół."], up: ["Przewiń w górę", "Proszę przewiń w górę"],
            none: [
                "Jak otworzyć Safari", "Jak zakończyć Safari", "Jak przewinąć w dół", "Nie otwieraj Safari", "Nie zamykaj Safari",
                "Nie przewijaj w dół", "Otwórz Safari i napisz wiadomość", "Zakończ Safari i otwórz Chrome", "Zamknij Safari",
                "Jeśli Safari jest otwarte, zakończ je",
            ]
        ),
        .init(
            language: "pt-BR",
            open: [("Abra o Safari", "Safari"), ("Abre o Safari", "Safari"), ("Abra o Safari, por favor.", "Safari")],
            quit: [("Encerre o Safari", "Safari"), ("Encerrar o Safari", "Safari")],
            down: ["Role para baixo", "Por favor role para baixo."], up: ["Role para cima", "Role para cima, por favor"],
            none: [
                "Como abro o Safari", "Como encerrar o Safari", "Como faço para rolar para baixo", "Não abra o Safari", "Não encerre o Safari",
                "Não role para baixo", "Abra o Safari e escreva uma mensagem", "Encerre o Safari e abra o Chrome", "Feche o Safari",
                "Se o Safari estiver aberto, encerre",
            ]
        ),
        .init(
            language: "ru",
            open: [
                ("Открой Safari", "Safari"), ("Открой пожалуйста Safari", "Safari"), ("Пожалуйста, открой Safari.", "Safari"),
                ("Переключись на Safari", "Safari"),
            ],
            quit: [("Заверши Safari", "Safari"), ("Выйди из Safari", "Safari")],
            down: ["Прокрути вниз", "Прокрути вниз, пожалуйста."], up: ["Прокрути вверх", "Прокрути пожалуйста вверх"],
            none: [
                "Как открыть Safari", "Как завершить Safari", "Как прокрутить вниз", "Не открывай Safari", "Не завершай Safari",
                "Не прокручивай вниз", "Открой Safari и напиши сообщение", "Заверши Safari и открой Chrome", "Закрой Safari",
                "Если Safari открыт, заверши его",
            ]
        ),
        .init(
            language: "sk",
            open: [("Otvor Safari", "Safari"), ("Otvor prosím Safari.", "Safari"), ("Prepni na Safari", "Safari")],
            quit: [("Ukonči Safari", "Safari"), ("Ukonči prosím Safari.", "Safari")],
            down: ["Posuň nadol", "Posuň prosím nadol."], up: ["Posuň nahor", "Prosím posuň nahor"],
            none: [
                "Ako otvorím Safari", "Ako ukončím Safari", "Ako sa posuniem nadol", "Neotváraj Safari", "Neukončuj Safari",
                "Otvor Safari a napíš správu", "Ukonči Safari a otvor Chrome", "Zatvor Safari", "Ak je Safari otvorené, ukonči ho",
            ]
        ),
        .init(
            language: "so",
            open: [("Fur Safari", "Safari"), ("Fadlan fur Safari.", "Safari")],
            quit: [("Ka bax Safari", "Safari"), ("Fadlan ka bax Safari.", "Safari")],
            down: ["Hoos u wareeji", "Fadlan hoos u wareeji."], up: ["Kor u wareeji", "Fadlan kor u wareeji"],
            none: [
                "Sideen u furaa Safari", "Sideen uga baxaa Safari", "Sideen hoos ugu wareejiyaa", "Ha furin Safari", "Ha ka bixin Safari",
                "Fur Safari oo qor fariin", "Ka bax Safari oo fur Chrome", "Xir Safari", "Haddii Safari furan yahay, ka bax",
            ]
        ),
        .init(
            language: "tr",
            open: [("Safari'yi aç", "Safari"), ("Lütfen Safari’yi aç.", "Safari"), ("Safari'ye geç", "Safari")],
            quit: [("Safari'den çık", "Safari"), ("Lütfen Safari'den çık.", "Safari")],
            down: ["Aşağı kaydır", "Lütfen aşağı kaydır."], up: ["Yukarı kaydır", "Yukarı kaydır lütfen"],
            none: [
                "Safari'yi nasıl açarım", "Safari'den nasıl çıkarım", "Nasıl aşağı kaydırırım", "Safari'yi açma", "Safari'den çıkma",
                "Aşağı kaydırma", "Safari'yi aç ve bir mesaj yaz", "Safari'den çık ve Chrome'u aç", "Safari'yi kapat",
                "Safari açıksa kapat",
            ]
        ),
        .init(
            language: "uk",
            open: [
                ("Відкрий Safari", "Safari"), ("Відкрий будь ласка Safari.", "Safari"), ("Будь ласка, відкрий Safari", "Safari"),
                ("Перейди до Safari", "Safari"),
            ],
            quit: [("Заверши Safari", "Safari"), ("Вийди з Safari", "Safari")],
            down: ["Прокрути вниз", "Прокрути вниз, будь ласка."], up: ["Прокрути вгору", "Прокрути будь ласка вгору"],
            none: [
                "Як відкрити Safari", "Як завершити Safari", "Як прокрутити вниз", "Не відкривай Safari", "Не завершуй Safari",
                "Не прокручуй вниз", "Відкрий Safari і напиши повідомлення", "Заверши Safari і відкрий Chrome", "Закрий Safari",
                "Якщо Safari відкритий, заверши його",
            ]
        ),
        .init(
            language: "zh-Hans",
            open: [
                ("打开备忘录", "备忘录"), ("请打开 Safari。", "Safari"), ("帮我打开微信", "微信"), ("切换到 Safari", "Safari"),
            ],
            quit: [("退出 Safari", "Safari"), ("请退出微信！", "微信")],
            down: ["向下滚动", "请往下滚动。"], up: ["向上滚动", "往上滚动一下～"],
            none: [
                "怎么打开 Safari", "如何退出 Safari", "怎么向下滚动", "为什么打开 Safari 这么慢", "不要打开 Safari", "别退出 Safari",
                "不要向下滚动", "打开备忘录，新建一条", "打开备忘录然后新建一条", "退出 Safari 并打开 Chrome", "关闭 Safari",
                "如果 Safari 开着就退出它",
            ]
        ),
        .init(
            language: "zh-Hant",
            open: [
                ("打開備忘錄", "備忘錄"), ("請打開 Safari。", "Safari"), ("幫我開啟 Safari", "Safari"), ("切換到 Safari", "Safari"),
            ],
            quit: [("結束 Safari", "Safari"), ("請退出 Safari。", "Safari")],
            down: ["向下捲動", "請往下捲動。"], up: ["向上捲動", "往上捲動"],
            none: [
                "怎麼打開 Safari", "如何結束 Safari", "怎麼向下捲動", "不要打開 Safari", "別結束 Safari", "不要向下捲動",
                "打開備忘錄，新增一則", "打開備忘錄然後新增一則", "結束 Safari 並開啟 Chrome", "關閉 Safari", "如果 Safari 開著就結束它",
            ]
        ),
    ]
}
