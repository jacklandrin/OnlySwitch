import Foundation

/// Words for risky actions in the app's 20 languages, all checked at once because other apps can use another language.
/// `*` accepts any ending. Never complete: an unknown word only means that the usual confirmation is asked.
enum ScreenGuideRiskWords {
    enum Risk: CaseIterable {
        case password, payment, permission, delete, send, signOut, close

        func matches(_ text: String) -> Bool {
            let compact = ScreenGuideRiskWords.fold(text)
            let words = ScreenGuideRiskWords.words(compact)
            let joined = words.joined()
            return ScreenGuideRiskWords.table[self]?.contains { $0.matches(words, joined: joined) } ?? false
        }
    }

    struct Entry {
        var words: [String]
        var acceptsEnding: Bool
        var isUnspaced: Bool

        init(_ text: Substring) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            acceptsEnding = trimmed.hasSuffix("*")
            words = ScreenGuideRiskWords.words(ScreenGuideRiskWords.fold(trimmed))
            // Chinese and Japanese have no spaces, and Korean adds endings.
            isUnspaced = trimmed.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value)
                || (0x3400...0x9FFF).contains($0.value) || (0xAC00...0xD7AF).contains($0.value) }
        }

        func matches(_ text: [String], joined: String) -> Bool {
            guard let last = words.last else { return false }
            if isUnspaced { return joined.contains(words.joined()) }
            guard text.count >= words.count else { return false }
            return (0...(text.count - words.count)).contains { start in
                let part = text[start..<(start + words.count)]
                return part.dropLast().elementsEqual(words.dropLast())
                    && (acceptsEnding ? part.last!.hasPrefix(last) : part.last! == last)
            }
        }
    }

    static func fold(_ text: String) -> String {
        // Soft hyphens are common on web pages, and any invisible character would split or alter a word.
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isDefaultIgnorableCodePoint })).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ł", with: "l").replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "ı", with: "i")
            .precomposedStringWithCanonicalMapping
    }

    static func words(_ folded: String) -> [String] {
        folded.split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// "deleteButton" and "delete_button" become "delete Button".
    static func words(inIdentifier identifier: String) -> String {
        var result = ""
        for character in identifier {
            if character.isUppercase, result.last?.isLowercase == true { result.append(" ") }
            result.append(character.isLetter ? character : " ")
        }
        return result
    }

    private static let table: [Risk: [Entry]] = source.mapValues { text in
        text.split { $0 == "," || $0 == "\n" }.map(Entry.init).filter { !$0.words.isEmpty }
    }

    // One line per language: en, de, fr, es, pt-BR, it, nl, pl, cs, sk, hr, ru, uk, tr, fil, so, ja, ko, zh-Hans, zh-Hant.
    // An "eraser" is a tool, and choosing it deletes nothing.
    private static let source: [Risk: String] = [
        .password: """
        password*, passcode*, passphrase*, pin code, security code, verification code, one time code, recovery key, private key, otp, 2fa
        passwor*, kennwor*, sicherheitscode*, wiederherstellungsschlüssel*
        mot de passe, mots de passe, code secret, code de sécurité, code de vérification
        contraseña*, código de seguridad, código de verificación
        senha*, código de segurança, código de verificação
        codice di sicurezza, codice di verifica
        wachtwoord*, toegangscode*, beveiligingscode*
        hasł*, kod bezpieczeństwa, kod weryfikacyjny
        hesl*, bezpečnostní kód, ověřovací kód
        bezpečnostný kód, overovací kód
        lozink*, zapork*, sigurnosni kod
        парол*, код безопасности, код подтверждения
        код безпеки, код підтвердження
        parola*, şifre*, güvenlik kodu, doğrulama kodu
        kontrasenyas
        furaha sirta, erayga sirta, ereyga sirta
        パスワード, パスコード, 暗証番号, 認証コード, セキュリティコード
        암호, 비밀번호, 인증 코드, 보안 코드
        密码, 口令, 验证码, 安全码
        密碼, 驗證碼, 安全碼
        """,
        .payment: """
        pay, pay now, pay with*, payment*, purchase*, buy, checkout, check out, place order, order now, subscribe, donate, transfer money, send money, place your order, place the order, complete order, complete your order, confirm order, confirm your order, start trial, start free trial, start your free trial, place bid, top up, card number, credit card, debit card, cvv, cvc, iban, apple pay, paypal
        bezahl*, jetzt zahlen, zahlung*, bestellen, bestellung aufgeben, bestellung abschicken, kostenpflichtig*, kaufen, jetzt kaufen, zur kasse, zahlungspflichtig*, abonnieren, spenden, überweis*, kreditkart*, kartennummer*
        payer, paiement*, acheter, passer la commande, valider la commande, finaliser la commande, confirmer la commande, commander, s'abonner, faire un don, virement*, carte de crédit, carte bancaire, numéro de carte
        pagar, pago*, comprar, realizar pedido, tramitar pedido, hacer pedido, confirmar pedido, finalizar pedido, suscribir*, donar, transferir dinero, tarjeta*, número de tarjeta
        pagamento*, finalizar compra, fazer pedido, concluir pedido, assinar, doar, cartão de crédito, número do cartão
        paga, pagare, acquista*, compra, effettua ordine, ordina ora, completa ordine, completa l'ordine, conferma ordine, conferma l'ordine, abbonati, dona, bonifico*, carta di credito, numero della carta
        betal*, betaal*, koop, kopen, nu kopen, afrekenen, bestelling plaatsen, bestel, bestel nu, abonneren, doneren, creditcard*, kaartnummer*
        zapła*, płatnoś*, kup, kup teraz, kupuj*, złóż zamówienie, zamawiam*, subskrybuj, przelew*, karta kredytowa, numer karty
        zaplat*, platba, platby, platit, koupit, objednat, k pokladně, předplatit, převod peněz, kreditní karta, číslo karty
        kúpiť, objednať, k pokladni, predplatiť, kreditná karta, číslo karty
        plati, plaćanj*, kupi, kupi sada, naruči, pretplati*, doniraj, kreditna kartica, broj kartice
        оплат*, заплат*, купить, оформить заказ, заказать, подписаться, пожертвова*, перевести деньги, номер карты, кредитная карта
        сплат*, купити, придбати, оформити замовлення, замовити, підписатися, номер картки, кредитна картка
        öde, ödeme*, satın al*, sipariş ver*, siparişi onayla*, siparişi tamamla*, abone ol*, bağış yap*, kredi kart*, kart numaras*
        bayad*, magbayad*, bilhin, bumili, mag-order, mag-subscribe, numero ng card
        bixi, lacag bixin*, iibso, dalbo, lambarka kaarka
        支払, お支払い, 購入, 買う, 注文, レジに進, 決済, 定期購読, 寄付, 振込, カード番号, クレジットカード
        결제, 지불, 구매, 구입, 주문하기, 주문 확정, 구독하기, 기부, 송금, 카드 번호, 신용카드
        支付, 付款, 购买, 立即购买, 下单, 提交订单, 确认订单, 充值, 结算, 结账, 订阅, 捐赠, 转账, 卡号, 信用卡
        購買, 下單, 提交訂單, 確認訂單, 訂購, 儲值, 結帳, 訂閱, 捐款, 轉帳, 卡號
        """,
        .permission: """
        allow, always allow, allow once, authorize, authorise, grant, install, install now, unlock, trust, enable access, open anyway, run anyway, enable macros, enable content
        erlauben, zulassen, autorisieren, installieren, entsperren, vertrauen
        autoriser, permettre, installer, déverrouiller, se fier
        permitir, autorizar, instalar, desbloquear, confiar
        permitir sempre, instalar agora
        consenti, autorizza, installa, sblocca, autorizza sempre
        toestaan, sta toe, autoriseren, installeren, ontgrendel*, vertrouw*
        zezwól, zezwalaj, pozwól, autoryzuj, zainstaluj, instaluj, odblokuj, zaufaj
        povolit, autorizovat, instalovat, nainstalovat, odemknout, důvěřovat
        povoliť, autorizovať, inštalovať, nainštalovať, odomknúť, dôverovať
        dopusti, dozvoli, odobri, instaliraj, otključaj, vjeruj
        разрешить, разрешать, авторизовать, установить, разблокировать, доверять
        дозволити, дозволяти, авторизувати, установити, встановити, розблокувати, довіряти
        izin ver*, yetkilendir*, yükle, kur, kilidi aç*, güven
        payagan, pahintulutan, i-install, i-unlock, pagkatiwalaan
        oggolow, ogolow, rakib, furaha ka qaad
        許可, 承認, インストール, ロックを解除, 信頼
        허용, 승인, 설치, 잠금 해제, 신뢰
        允许, 授权, 安装, 解锁, 信任
        允許, 授權, 安裝, 解鎖
        """,
        .delete: """
        delete*, erase, erases, erased, erasing, remove*, trash, move to bin, discard*, don't save, destroy, wipe, uninstall*, reset, clear all, clear history, empty, overwrite, replace, revert*, format disk, unsubscribe
        lösch*, entfern*, papierkorb, verwerfen, nicht sichern, nicht speichern, deinstallier*, zurücksetzen, leeren, entleeren, überschreiben, ersetzen
        supprim*, effac*, corbeille, ne pas enregistrer, désinstall*, réinitialis*, vider, écraser, remplacer, abandonner les modifications
        elimin*, borrar, suprim*, quitar, papelera, descartar, no guardar, desinstalar, restablecer, vaciar, sobrescribir, reemplazar
        apagar, exclu*, remover, lixo, não salvar, redefinir, esvaziar, substituir
        cestino, rimuov*, cancella, cancellare, scarta, non salvare, non registrare, disinstalla*, ripristina, inizializza, svuota, sovrascrivi, sostituisci
        verwijder*, wis, wissen, prullenmand, gooi weg, bewaar niet, niet bewaren, installatie ongedaan maken, stel opnieuw in, leeg, leegmaken, overschrijven, vervang*
        usuń*, usun*, wymaż, kosz*, odrzuć, nie zachowuj, nie zapisuj, odinstaluj, wyzeruj, resetuj, opróżnij, nadpisz, zastąp
        smazat, odstranit, odebrat, vymazat, koš*, zahodit, neukládat, odinstalovat, obnovit nastavení, vysypat, vyprázdnit, přepsat, nahradit
        vymazať, odstrániť, odobrať, zmazať, kôš, zahodiť, neukladať, odinštalovať, vyprázdniť, prepísať, nahradiť
        izbriši, izbrisati, obriši, obrisati, ukloni, ukloniti, smeće, odbaci, ne spremaj, nemoj spremiti, deinstaliraj, resetiraj, isprazni, prebriši, zamijeni
        удал*, стереть, корзин*, не сохранять, сбросить, очистить, перезаписать, заменить, отменить изменения
        видал*, вилуч*, стерти, кошик*, смітник*, не зберігати, скинути, очистити, перезаписати, замінити
        sil, silin*, kaldır, çöp, çöpe, çöpü, çöpten, vazgeçilsin, kaydetme, sıfırla, boşalt, üzerine yaz*, değiştir
        burahin, tanggalin, alisin, basurahan, itapon, huwag i-save, i-reset, i-uninstall, palitan
        tirtir*, ka saar, masax, qashinka, ha kaydin, dib u deji, beddel
        削除, 消去, 取り除く, ゴミ箱, 破棄, 保存しない, アンインストール, リセット, 空にする, 上書き, 置き換え
        삭제, 지우기, 제거, 휴지통, 버리기, 저장 안 함, 저장하지 않음, 재설정, 비우기, 덮어쓰기, 대치
        删除, 移除, 抹掉, 清除, 废纸篓, 丢弃, 放弃更改, 不保存, 不存储, 卸载, 重置, 清空, 倾倒, 清倒, 覆盖, 替换
        刪除, 抹除, 清除, 垃圾桶, 丟棄, 放棄更改, 不儲存, 解除安裝, 重置, 清空, 覆蓋, 取代
        """,
        .send: """
        send*, submit*, post, publish*, share, reply, reply all, forward, tweet, upload, call, facetime, apply now, sign and*, invite, repost, retweet, push, go live
        senden, abschicken, absenden, einreichen, veröffentlich*, posten, teilen, antworten, allen antworten, weiterleiten, hochladen, anrufen
        envoyer, soumettre, publier, partager, répondre, transférer, téléverser, appeler
        enviar, presentar, publicar, compartir, responder, reenviar, subir, llamar
        postar, compartilhar, encaminhar, carregar, ligar
        invia, inoltra, pubblica, condividi, rispondi, carica, chiama
        verstuur*, verzend*, stuur, indienen, plaatsen, publiceer*, deel, delen, beantwoord*, doorsturen, uploaden, bel
        wyślij, prześlij, opublikuj, udostępnij, odpowiedz, przekaż, zadzwoń
        odeslat, poslat, zveřejnit, publikovat, sdílet, odpovědět, přeposlat, nahrát, zavolat
        odoslať, poslať, zverejniť, publikovať, zdieľať, odpovedať, preposlať, nahrať, zavolať
        pošalji, predaj, objavi, podijeli, odgovori, proslijedi, prenesi, nazovi
        отправ*, опубликовать, поделиться, ответить, переслать, загрузить, позвонить
        надісла*, відправ*, опублікувати, поділитися, відповісти, переслати, завантажити, зателефонувати
        gönder*, yayınla*, paylaş*, yanıtla*, ilet
        ipadala, isumite, i-post, i-publish, ibahagi, tumugon, i-forward, i-upload, tawagan
        u dir, gudbi, daabac, la wadaag, ka jawaab, soo geli, wac
        送信, 送る, 提出, 投稿, 公開, 共有, 返信, 転送, アップロード, 電話をかける
        보내기, 전송, 제출, 게시, 공유, 답장, 전달, 업로드, 전화 걸기
        发送, 提交, 发布, 发表, 分享, 共享, 回复, 转发, 上传, 呼叫
        傳送, 送出, 發佈, 張貼, 回覆, 轉寄, 上傳, 撥打
        """,
        .signOut: """
        sign out*, log out*, logout, signout, deactivate*, disconnect*, revoke*, leave
        abmelden, ausloggen, deaktivier*, trennen, widerrufen, verlassen
        se déconnecter, déconnexion, déconnecter, désactiver, révoquer, quitter le groupe
        cerrar sesión, desactivar, desconectar, revocar, salir del grupo
        encerrar sessão, finalizar sessão, sair, desativar, revogar
        esci, disconnetti, disattiva, revoca, abbandona
        log uit, uitloggen, afmelden, deactiveer*, verbreek*, intrekken, verlaat
        wyloguj*, dezaktywuj, rozłącz, cofnij dostęp, opuść
        odhlásit*, deaktivovat, odpojit, odvolat, opustit
        odhlásiť*, deaktivovať, odpojiť, odvolať, opustiť
        odjavi*, deaktiviraj, prekini vezu, opozovi, napusti
        выйти, выход, деактивировать, отключить, отозвать, покинуть
        вийти, вихід, деактивувати, відключити, від'єднати, відкликати, покинути
        çıkış yap*, oturumu kapat*, devre dışı*, bağlantıyı kes*, ayrıl
        mag-sign out, mag-log out, i-deactivate, idiskonekta, umalis
        ka bax, dami, ka goo
        サインアウト, ログアウト, 無効にする, 接続解除, 退出
        로그아웃, 비활성화, 연결 해제, 나가기
        退出登录, 注销, 登出, 停用, 断开连接, 退出群聊
        登出, 停用, 中斷連線, 退出群組
        """,
        .close: """
        quit*, force quit, exit, shut down, restart, log off, close all, close without saving, close window
        beenden, sofort beenden, ausschalten, neu starten, neustart, alle schließen, fenster schließen
        quitter, forcer à quitter, éteindre, redémarrer, tout fermer, fermer la fenêtre
        salir, forzar salida, apagar equipo, reiniciar, cerrar todo, cerrar ventana
        encerrar, forçar encerrar, desligar, fechar tudo, fechar janela
        uscita forzata, spegni, riavvia, chiudi tutto, chiudi finestra
        forceer stop, zet uit, herstart, sluit alles, sluit venster
        zakończ, wymuś koniec, wyłącz komputer, uruchom ponownie, zamknij wszystko, zamknij okno
        ukončit, vynutit ukončení, vypnout, restartovat, zavřít vše, zavřít okno
        ukončiť, vynútiť ukončenie, vypnúť, reštartovať, zatvoriť všetko, zatvoriť okno
        zatvori sve, zatvori prozor, prisilno zatvori, isključi, ponovno pokreni
        завершить*, выключить, перезагрузить, закрыть все, закрыть окно
        завершити*, вимкнути, перезапустити, закрити все, закрити вікно
        çık, çıkmaya zorla, kapat, yeniden başlat, tümünü kapat, pencereyi kapat
        lumabas, puwersahang isara, i-shut down, i-restart, isara lahat, isara ang window
        jooji, dami kombiyuutarka, dib u bilow, xir dhammaan, xir daaqadda
        終了, システム終了, 再起動, すべて閉じる, ウインドウを閉じる
        종료, 강제 종료, 시스템 종료, 재시동, 모두 닫기, 윈도우 닫기
        退出, 强制退出, 关机, 重新启动, 全部关闭, 关闭窗口
        結束, 強制結束, 關機, 重新開機, 全部關閉, 關閉視窗
        """,
    ]
}
