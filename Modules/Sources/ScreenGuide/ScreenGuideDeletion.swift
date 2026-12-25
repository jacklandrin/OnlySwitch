/// When a deletion is confirmed by the user instead of being left to them.
///
/// The user decided this: each deletion needs its own confirmation, whatever the settings say, and only what is gone for good is
/// left to them. Loosening it is a security decision.
enum ScreenGuideDeletion {
    /// Whether one of the user's messages speaks of deleting. A sentence that forbids it also counts, which costs nothing:
    /// the step still asks.
    static func isAsked(in messages: [String]) -> Bool { messages.contains { matches($0, asked) || matches($0, implied) || impliesInChinese($0) } }

    /// Whether a control speaks of deleting in words that are no risk of their own, such as "Clear".
    static func isMeant(by names: [String]) -> Bool { names.contains { matches($0, asked) } }

    /// Whether one of these names is an eraser's.
    static func namesEraser(_ names: [String]) -> Bool {
        names.contains { matches(ScreenGuideRiskWords.words(inIdentifier: $0), erasers) || matches($0, erasers) }
    }

    /// Not for what is gone for good, also when only the dialog around it says so.
    static func mayBeConfirmed(names: [String], dialogTexts: [String]) -> Bool {
        !names.contains { matches($0, conclusive) } && !dialogTexts.contains { matches($0, conclusive) }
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
    empty, uninstall*, reset, overwrite, replace, discard*, don't save, destroy, wipe, clear history, format, unsubscribe, revert*, permanent*, immediately, account, erase disk, erase all content, deleted items, deleted messages, can't be undone, cannot be undone, can't undo, cannot undo, irreversibl*, can't be recovered, cannot be recovered
    leeren, entleeren, gelöschte*, deinstallier*, zurücksetzen, überschreiben, ersetzen, verwerfen, nicht sichern, nicht speichern, endgültig*, sofort, konto, account, nicht widerrufen, nicht rückgängig, unwiderruflich*
    vider, supprimés, supprimées, désinstall*, réinitialis*, écraser, remplacer, abandonner les modifications, ne pas enregistrer, définitiv*, immédiatement, compte, irréversible*, pas être annulé*, pas annuler, irrécupérable*
    vaciar, eliminados, eliminadas, desinstalar, restablecer, sobrescribir, reemplazar, descartar, no guardar, permanente*, definitiv*, inmediatamente, cuenta, no se puede deshacer, no podrás deshacer, no puedes deshacer, irreversible*
    esvaziar, apagados, apagadas, excluídos, desinstalar, redefinir, substituir, descartar, não salvar, permanente*, definitiv*, imediatamente, conta, não pode ser desfeit*, não é possível desfazer, não poderá desfazer, irreversíve*
    svuota, eliminati, eliminate, adesso, disinstalla*, ripristina, inizializza, sovrascrivi, sostituisci, scarta, non salvare, non registrare, definitiv*, subito, account, non può essere annullat*, non puoi annullare, non è possibile annullare, irreversibil*
    leeg, leegmaken, verwijderde, installatie ongedaan maken, stel opnieuw in, overschrijven, vervang*, gooi weg, bewaar niet, niet bewaren, definitief, onmiddellijk, account, niet ongedaan, onomkeerba*, onherroepelijk*
    opróżnij, usunięte, usuniętych, odinstaluj, wyzeruj, resetuj, nadpisz, zastąp, odrzuć, nie zachowuj, nie zapisuj, trwale, natychmiast, konto, nie można cofnąć, nie można tego cofnąć, nie będzie można cofnąć, nieodwracaln*
    vysypat, vyprázdnit, smazané, ihned, odinstalovat, obnovit nastavení, přepsat, nahradit, zahodit, neukládat, trvale, okamžitě, účet, nelze vrátit, nelze odvolat, nelze vzít zpět, nevratn*
    vyprázdniť, vymazané, odstránené, ihneď, odinštalovať, prepísať, nahradiť, zahodiť, neukladať, natrvalo, okamžite, účet, nie je možné vrátiť, nie je možné odvolať, nedá sa vrátiť, nemožno vrátiť, nezvratn*
    isprazni, izbrisane, obrisane, deinstaliraj, resetiraj, prebriši, zamijeni, odbaci, ne spremaj, nemoj spremiti, trajno, odmah, račun, ne može poništiti, nije moguće poništiti, ne može se poništiti, nepovratn*
    очистить, удаленные, сбросить, перезаписать, заменить, не сохранять, отменить изменения, навсегда, безвозвратно, немедленно, учетн*, нельзя отменить, невозможно отменить, нельзя будет отменить, необратим*
    очистити, видалені, скинути, перезаписати, замінити, не зберігати, назавжди, остаточно, негайно, обліков*, не можна скасувати, неможливо скасувати, не можна буде скасувати, незворотн*
    boşalt, silinen, silinmiş, sıfırla, üzerine yaz*, değiştir, kaydetme, kalıcı*, hemen, hesap*, hesabı*, geri alınamaz, geri alamazsınız, geri döndürülemez
    i-reset, i-uninstall, palitan, huwag i-save, permanente*, agad, account, hindi na maaaring i-undo, hindi maaaring i-undo, hindi na maibabalik
    masax, dib u deji, beddel, ha kaydin, joogto*, akoon*, lama soo celin karo, lagama noqon karo
    空にする, 削除済み, アンインストール, リセット, 上書き, 置き換え, 破棄, 保存しない, 完全に, すぐに, アカウント, 取り消せません, 取り消すことはできません, 取り消しできません, 元に戻せません, 元に戻すことはできません
    비우기, 삭제된, 재설정, 덮어쓰기, 대치, 버리기, 저장 안 함, 저장하지 않음, 영구, 즉시, 계정, 취소할 수 없, 되돌릴 수 없, 복구할 수 없
    倾倒, 清倒, 清空, 已删除, 卸载, 重置, 覆盖, 替换, 丢弃, 放弃更改, 不保存, 不存储, 永久, 彻底, 立即, 账户, 帐户, 账号, 帐号, 历史记录, 无法撤销, 不能撤销, 不可撤销, 无法还原, 无法恢复, 不能恢复, 不可恢复, 不可逆
    清空, 已刪除, 解除安裝, 重置, 覆蓋, 取代, 丟棄, 放棄更改, 不儲存, 永久, 徹底, 立即, 帳號, 帳戶, 瀏覽記錄, 無法還原, 無法復原, 無法回復, 無法撤銷, 不能復原, 不可復原, 不可逆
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
