/// The Share button and what its list offers. Pure.
public enum ScreenGuideSharing {
    /// Exactly "Share", with nothing else.
    static func isShare(_ labels: [String]) -> Bool { !labels.isEmpty && labels.allSatisfy { share.contains(joined($0)) } }

    /// Whether to find out if the button is in a toolbar.
    public static func looksLikeShareButton(_ facts: ScreenGuideElementFacts) -> Bool {
        ["AXButton", "AXMenuButton", "AXPopUpButton"].contains(facts.role) && isShare(facts.labels)
    }

    /// The Share button in the toolbar of a window opens a list. Elsewhere, "Share" can be the button that posts something.
    static func opensList(_ facts: ScreenGuideElementFacts) -> Bool {
        looksLikeShareButton(facts) && facts.isInToolbar && facts.dialogTexts.isEmpty && facts.openers.isEmpty
            // "shareButton" is fine, "sendAndShare" is not.
            && !sends(facts.placeholder) && !sends(words(facts.identifier).filter { !$0.hasPrefix("share") && !$0.hasPrefix("sharing") }.joined(separator: " "))
    }

    /// "Set Wallpaper" is in the list of the Share button. Its own name must not speak of sending as well.
    static func setsWallpaper(_ facts: ScreenGuideElementFacts) -> Bool {
        let names = ScreenGuideActPolicy.names(of: facts).filter { !$0.isEmpty }
        return facts.dialogTexts.isEmpty && facts.labels.contains { label in wallpaper.contains { $0.matches(words(label), joined: joined(label)) } }
            && !names.contains(where: sends)
    }

    static func sendsNothing(_ facts: ScreenGuideElementFacts) -> Bool { opensList(facts) || setsWallpaper(facts) }

    private static func sends(_ text: String) -> Bool { ScreenGuideRiskWords.Risk.send.matches(text) }
    private static func words(_ text: String) -> [String] { ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold(ScreenGuideRiskWords.words(inIdentifier: text))) }
    private static func joined(_ text: String) -> String { ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold(text)).joined() }

    // The 20 languages of the app.
    private static let share = Set([
        "Share", "Teilen", "Partager", "Compartir", "Compartilhar", "Partilhar", "Condividi", "Deel", "Delen", "Udostępnij", "Sdílet", "Zdieľať", "Podijeli",
        "Поделиться", "Поділитися", "Поширити", "Paylaş", "Ibahagi", "La wadaag", "共有", "공유", "分享", "共享",
    ].map(joined))

    private static let wallpaper = [
        "wallpaper", "desktop picture", "desktop background", "hintergrundbild", "schreibtischbild", "schreibtischhintergrund", "fond d'écran", "fond d’écran",
        "image de bureau", "fondo de pantalla", "fondo de escritorio", "imagen de escritorio", "papel de parede", "imagem da mesa", "sfondo scrivania", "imposta sfondo", "imposta come sfondo", "immagine scrivania",
        "bureaubladachtergrond", "stel achtergrond in", "als achtergrond", "bureaubladafbeelding", "tapeta", "tapetę", "obraz biurka", "tapetu", "obrázek plochy", "obrázok plochy", "postavi pozadinu",
        "kao pozadinu", "slika radne površine", "обои", "картинка рабочего стола", "шпалери", "картинка робочого стола", "duvar kağıdı", "masaüstü resmi", "壁紙",
        "デスクトップピクチャ", "배경화면", "데스크탑 사진", "壁纸", "墙纸", "桌面图片", "桌面背景", "桌布", "背景圖片", "桌面圖片",
    ].map { ScreenGuideRiskWords.Entry(Substring($0)) }
}
