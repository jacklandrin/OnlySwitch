/// When a deletion is confirmed by the user instead of being left to them.
///
/// The user decided this: their own words must ask for a deletion or for something else in its place, and each such step needs its own confirmation, whatever
/// the settings say. Loosening it is a security decision.
enum ScreenGuideDeletion {
    /// Whether one of the user's messages speaks of deleting. A sentence that forbids it also counts, which costs nothing:
    /// the step still asks.
    static func isAsked(in messages: [String]) -> Bool { messages.contains { matches($0, asked) || matches($0, implied) || impliesInChinese($0) } }

    /// Whether a control speaks of deleting in words that are no risk of their own, such as "Clear".
    static func isMeant(by names: [String]) -> Bool { names.contains { matches($0, asked) } }

    /// Whether what is drawn now may erase: an eraser was chosen, and nothing since then that may be another tool.
    static func erases(after records: [ScreenGuideActRecord]) -> Bool { chosenEraser(in: records, unknownEndsIt: false) != nil }

    /// Where the eraser in use was chosen. Closing the tools or choosing a width does not put it away, and neither does what
    /// was not done for certain. `unknownEndsIt`: whether a control Accessibility does not know may be another tool. Never when
    /// it is about asking the user.
    private static func chosenEraser(in records: [ScreenGuideActRecord], unknownEndsIt: Bool) -> Int? {
        guard let index = records.lastIndex(where: { isChoice($0) && isEraser($0.step) }) else { return nil }
        let role = role(of: records[index].step)
        let isPutAway = records[(index + 1)...].contains { later in
            guard isChoice(later), !notTaken.contains(later.outcome), later.outcome != .unconfirmed else { return false }
            // Another tool is the same kind of control.
            guard let role, let other = Self.role(of: later.step) else { return unknownEndsIt }
            return role == other
        }
        return isPutAway ? nil : index
    }

    private static let notTaken: Set<ScreenGuideStepOutcome> = [.failed, .notDone, .leftToUser]

    private static func isChoice(_ record: ScreenGuideActRecord) -> Bool {
        switch record.step.operation {
        case .press, .choose, .click: true
        default: false
        }
    }

    private static func isEraser(_ step: ScreenGuideStep) -> Bool {
        let pointed = step.pointed.compactMap(\.self).flatMap { $0.labels + [$0.identifier] }
        return (step.facts.labels + [step.facts.identifier] + pointed).contains {
            matches(ScreenGuideRiskWords.words(inIdentifier: $0), erasers) || matches($0, erasers)
        }
    }

    /// Nil where a click hit something Accessibility does not know.
    private static func role(of step: ScreenGuideStep) -> String? {
        guard case .click = step.operation else { return step.facts.role }
        return step.pointed.first?.map(\.role)
    }

    /// Whether an eraser was chosen for what the user asks for now, and nothing has been drawn with it yet.
    static func isEraserWaiting(_ records: [ScreenGuideActRecord], messages: [String]) -> Bool {
        guard isAsked(in: messages), let index = chosenEraser(in: records, unknownEndsIt: true), records[index].message == messages.count,
              !notTaken.contains(records[index].outcome) else { return false }
        return !records[(index + 1)...].contains { later in
            switch later.step.operation {
            case .draw: later.outcome != .notCanvas
            // The model went another way, such as the menu's delete command.
            case .choose, .openApp, .quitApp: true
            default: false
            }
        }
    }

    /// Not for what is gone for good or for a dialog that asks about it, and only for a control that says so by itself.
    static func mayBeConfirmed(names: [String], dialogTexts: [String]) -> Bool {
        !names.contains { matches($0, conclusive) } && !dialogTexts.contains { ScreenGuideRiskWords.Risk.delete.matches($0) || matches($0, conclusive) }
    }

    private static func matches(_ text: String, _ entries: [ScreenGuideRiskWords.Entry]) -> Bool {
        let words = ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold(text))
        let joined = words.joined()
        return entries.contains { $0.matches(words, joined: joined) }
    }

    private static func entries(_ text: String) -> [ScreenGuideRiskWords.Entry] {
        text.split { $0 == "," || $0 == "\n" }.map(ScreenGuideRiskWords.Entry.init).filter { !$0.words.isEmpty }
    }

    // One line per language: en, de, fr, es, pt-BR, it, nl, pl, cs, sk, hr, ru, uk, tr, fil, so, ja, ko, zh-Hans, zh-Hant.
    private static let asked = entries("""
    delete*, deleting, erase, erases, erased, erasing, remove*, removing, clear, rub out, get rid of, to the trash, to trash, trash it, trash this, trash the, to the bin
    lösch*, entfern*, radiere, radieren, ausradier*, wegradier*, in den papierkorb
    supprim*, effac*, enlev*, gommer, gommez, à la corbeille
    elimin*, borra, borrar, borre, bórralo, bórrala, bórralos, bórralas, suprim*, quita, quitar, quítalo, quítala, a la papelera
    apag*, exclu*, remov*, elimin*, limpar, limpe, para o lixo, no lixo
    cancell*, elimin*, rimuov*, toglie*, togli, svuota, nel cestino
    verwijder*, wis, wissen, gum uit, uitgummen, in de prullenmand
    usuń*, usun*, wymaż*, skasuj*, zmaż*, wyczyść, do kosza
    smaž*, smazat, odstra*, vymaž*, vymazat, do koše
    vymaž*, vymazať, odstrá*, zmaž*, zmazať, do koša
    izbriš*, obriš*, briš*, uklon*, očisti, u smeće
    удал*, сотр*, стере*, стира*, убер*, очист*, в корзину
    видал*, вилуч*, зітр*, стер*, прибер*, у кошик, у смітник, до смітника
    sil, silin*, silip, siler*, kaldır*, temizle*, çöpe, çöp sepetine
    burahin, alisin, tanggalin, i-delete, i-erase, sa basurahan, sa trash
    tirtir*, masax*, ka saar*
    削除, 消去, 消して, 消す, 消し, 取り除, ゴミ箱
    삭제, 지워, 지우, 제거, 휴지통
    删, 擦除, 擦掉, 擦去, 擦了, 擦干净, 废纸篓, 垃圾桶, 垃圾箱, 去掉, 清除, 清空, 抹掉, 抹去, 移除
    刪, 擦除, 擦掉, 擦去, 擦了, 擦乾淨, 廢紙簍, 垃圾桶, 去掉, 清除, 清空, 抹掉, 抹去, 移除
    """)

    /// "I no longer want the cat", but not "don't touch the others". And "erase" as speech recognition mishears it, but not
    /// "check, except for".
    private static func impliesInChinese(_ message: String) -> Bool {
        ["(?<!要)不要[^，。！？,.!?]{0,12}了", "(?<!检|檢)查除(?!了)"].contains { message.range(of: $0, options: .regularExpression) != nil }
    }

    /// What is there now has to go for something else, and how speech recognition mishears "erase" in Chinese.
    private static let implied = entries("""
    replace*, instead, redraw, start over, throw away
    ersetz*, stattdessen, statt, neu zeichnen
    remplac*, à la place, au lieu, redessin*
    reemplaz*, sustitu*, en lugar, en vez
    substitu*, em vez, no lugar
    sostitu*, invece, al posto
    vervang*, in plaats
    zastąp*, zamień, zamiast
    nahrad*, nahraz*, namiesto
    zamijen*, umjesto
    замен*, вместо, замін*, замість
    değiştir*
    palitan, sa halip
    beddel*
    置き換え, 代わりに, 描き直
    바꿔, 대신, 다시 그려
    换成, 换掉, 替换, 改成, 改画, 重画, 重新画, 不想要, 去除, 抹除, 扔掉, 丢掉, 涂掉, 插除, 擦出, 插掉
    換成, 換掉, 替換, 改成, 改畫, 重畫, 重新畫, 不想要, 去除, 抹除, 扔掉, 丟掉, 塗掉, 插除, 擦出, 插掉
    """)

    private static let erasers = entries("""
    eraser*, radiergummi*, gomme*, goma, borrador, borracha, gomma, gum, vlakgum, gumka, guma, gumica, brisalo, ластик*, гумка, резинка, silgi*, pambura, masaxaad*
    消しゴム, 지우개, 橡皮
    """)

    private static let conclusive = entries("""
    empty, uninstall*, reset, overwrite, replace, discard*, don't save, destroy, wipe, clear history, format, unsubscribe, revert*, permanent*, immediately, account, erase disk, erase all content, deleted items, deleted messages
    leeren, entleeren, gelöschte*, deinstallier*, zurücksetzen, überschreiben, ersetzen, verwerfen, nicht sichern, nicht speichern, endgültig*, sofort, konto, account
    vider, supprimés, supprimées, désinstall*, réinitialis*, écraser, remplacer, abandonner les modifications, ne pas enregistrer, définitiv*, immédiatement, compte
    vaciar, eliminados, eliminadas, desinstalar, restablecer, sobrescribir, reemplazar, descartar, no guardar, permanente*, definitiv*, inmediatamente, cuenta
    esvaziar, apagados, apagadas, excluídos, desinstalar, redefinir, substituir, descartar, não salvar, permanente*, definitiv*, imediatamente, conta
    svuota, eliminati, eliminate, adesso, disinstalla*, ripristina, inizializza, sovrascrivi, sostituisci, scarta, non salvare, non registrare, definitiv*, subito, account
    leeg, leegmaken, verwijderde, installatie ongedaan maken, stel opnieuw in, overschrijven, vervang*, gooi weg, bewaar niet, niet bewaren, definitief, onmiddellijk, account
    opróżnij, usunięte, usuniętych, odinstaluj, wyzeruj, resetuj, nadpisz, zastąp, odrzuć, nie zachowuj, nie zapisuj, trwale, natychmiast, konto
    vysypat, vyprázdnit, smazané, ihned, odinstalovat, obnovit nastavení, přepsat, nahradit, zahodit, neukládat, trvale, okamžitě, účet
    vyprázdniť, vymazané, odstránené, ihneď, odinštalovať, prepísať, nahradiť, zahodiť, neukladať, natrvalo, okamžite, účet
    isprazni, izbrisane, obrisane, deinstaliraj, resetiraj, prebriši, zamijeni, odbaci, ne spremaj, nemoj spremiti, trajno, odmah, račun
    очистить, удаленные, сбросить, перезаписать, заменить, не сохранять, отменить изменения, навсегда, безвозвратно, немедленно, учетн*
    очистити, видалені, скинути, перезаписати, замінити, не зберігати, назавжди, остаточно, негайно, обліков*
    boşalt, silinen, silinmiş, sıfırla, üzerine yaz*, değiştir, kaydetme, kalıcı*, hemen, hesap*, hesabı*
    i-reset, i-uninstall, palitan, huwag i-save, permanente*, agad, account
    masax, dib u deji, beddel, ha kaydin, joogto*, akoon*
    空にする, 削除済み, アンインストール, リセット, 上書き, 置き換え, 破棄, 保存しない, 完全に, すぐに, アカウント
    비우기, 삭제된, 재설정, 덮어쓰기, 대치, 버리기, 저장 안 함, 저장하지 않음, 영구, 즉시, 계정
    倾倒, 清倒, 清空, 已删除, 卸载, 重置, 覆盖, 替换, 丢弃, 放弃更改, 不保存, 不存储, 永久, 彻底, 立即, 账户, 帐户, 账号, 帐号, 历史记录
    清空, 已刪除, 解除安裝, 重置, 覆蓋, 取代, 丟棄, 放棄更改, 不儲存, 永久, 徹底, 立即, 帳號, 帳戶, 瀏覽記錄
    """)
}

/// Whether the user speaks of OnlySwitch's desktop pet, which no picture of another app shows.
enum ScreenGuidePetMention {
    static func isIn(_ messages: [String]) -> Bool {
        messages.contains { message in
            let text = ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold(message)).joined()
            return names.contains { text.contains($0) }
        }
    }

    /// The name in every language of the app, and what people call it.
    private static let names = [
        "Desktop Pet", "Desk Pet", "Desktop-Haustier", "Desktop-huisdier", "Mascota de escritorio", "Compagnon de bureau",
        "Ljubimac na radnoj površini", "Mascotte del desktop", "Pupil na pulpicie", "Mascote da área de trabalho",
        "Питомец на рабочем столе", "Mazlíček na ploše", "Zvieratko na ploche", "Xayawaanka Desktop-ka", "Masaüstü evcil hayvanı",
        "Улюбленець на робочому столі", "デスクトップペット", "デスクトップのペット", "데스크톱 펫", "데스크탑 펫", "桌面宠物", "桌宠", "桌面上的宠物",
        "桌面寵物", "桌寵", "桌面上的寵物",
    ].map { ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold($0)).joined() }
}
