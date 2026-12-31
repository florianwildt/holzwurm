import Foundation
import NaturalLanguage

/// Wörter für Belege, die weder deutsch noch englisch sind. Alle Vergleiche laufen über `folded`, also ohne Akzente und in Kleinschreibung.
enum ForeignWords {
    /// Sprache des Belegs; nil, solange er deutsch oder englisch sein kann. Dann gelten allein die Regeln für diese beiden Sprachen.
    static func language(of lines: [TextLine]) -> String? {
        // Am Stück entscheidet fast allein der Anfang, bei Belegen also Name und Straße. Deshalb zählt jede Zeile nach ihrer Länge.
        let recognizer = NLLanguageRecognizer()
        var shares: [NLLanguage: Double] = [:], letters = 0
        for line in lines {
            let count = line.text.filter(\.isLetter).count
            letters += count
            guard count >= 4 else { continue }
            recognizer.reset()
            recognizer.processString(line.text)
            for (language, share) in recognizer.languageHypotheses(withMaximum: 8) { shares[language, default: 0] += share * Double(count) }
        }
        let own = (shares.removeValue(forKey: .german) ?? 0) + (shares.removeValue(forKey: .english) ?? 0)
        guard letters >= 24, let best = shares.max(by: { $0.value < $1.value }), best.value > own * 1.4 else { return nil }
        return best.key.rawValue
    }

    static func folded(_ text: String) -> String {
        var result = text.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        for (letter, plain) in [("ł", "l"), ("ø", "o"), ("đ", "d"), ("æ", "ae"), ("œ", "oe"), ("ı", "i"), ("’", "'")] { result = result.replacingOccurrences(of: letter, with: plain) }
        return result
    }

    /// Findet ein Suchwort am Wortanfang, damit auch gebeugte und zusammengesetzte Formen zählen.
    static func range(of word: String, in text: String) -> Range<String.Index>? {
        var start = text.startIndex
        while let range = text.range(of: word, range: start..<text.endIndex) {
            if range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter { return range }
            start = range.upperBound
        }
        return nil
    }

    static func contains(_ text: String, _ pattern: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    // MARK: Typ

    static let keywords: [DocumentType: [(String, Double)]] = [
        .invoice: words(2, "facture, factura, fattura, fatura, factuur, faktura, lasku, számla, račun, arve, rēķins, sąskaita, фактура"),
        .receipt: words(3, "ticket de caisse, ticket de compra, factura simplificada, documento commerciale, bon fiscal, fiskalni račun, perakende satış fişi, pokladní doklad, pokladničný doklad, potvrda o plaćanju, касова бележка, касов бон")
            + words(2.5, "reçu, quittance, recibo, scontrino, ricevuta, talão, kassabon, kvitto, kvittering, kassakvitto, kuitti, paragon, účtenka, chitanță, nyugta, kviitung, kassatšekk, čeks, kvīts, kvitas, makbuz, bilgi fişi"),
        .deliveryNote: words(2.5, "bon de livraison, bordereau de livraison, albarán, nota de entrega, documento di trasporto, bolla di consegna, guia de remessa, guia de transporte, pakbon, leveringsbon, vrachtbrief, følgeseddel, följesedel, lähete, lähetysluettelo, dowód dostawy, wydanie zewnętrzne, list przewozowy, dodací list, aviz de însoțire, szállítólevél, otpremnica, dobavnica, saateleht, pavadzīme, važtaraštis, стокова разписка, irsaliye, sevk irsaliyesi"),
        .orderConfirmation: words(3, "confirmation de commande, accusé de réception de commande, confirmación de pedido, confirmación del pedido, conferma d'ordine, conferma ordine, conferma dell'ordine, confirmação de encomenda, orderbevestiging, opdrachtbevestiging, ordrebekræftelse, orderbekräftelse, tilausvahvistus, potwierdzenie zamówienia, potvrzení objednávky, potvrdenie objednávky, confirmare de comandă, confirmarea comenzii, rendelés visszaigazolás, rendelés-visszaigazolás, potvrda narudžbe, potrditev naročila, tellimuse kinnitus, pasūtījuma apstiprinājums, užsakymo patvirtinimas, потвърждение на поръчка, sipariş onayı"),
        .offer: words(2.5, "devis, offre de prix, presupuesto, cotización, preventivo, offerta, orçamento, offerte, prijsopgave, tilbud, offert, tarjous, oferta, nabídka, cenová ponuka, ponuka, ofertă, árajánlat, ajánlat, ponuda, ponudba, predračun, hinnapakkumine, piedāvājums, pasiūlymas, оферта, teklif, fiyat teklifi"),
        .reminder: words(3, "rappel de paiement, lettre de relance, relance, mise en demeure, recordatorio de pago, requerimiento de pago, sollecito, lembrete de pagamento, aviso de pagamento, betalingsherinnering, aanmaning, rykker, betalingspåmindelse, betalningspåminnelse, inkassokrav, maksumuistutus, maksukehotus, wezwanie do zapłaty, upomínka, upomienka, somație de plată, notificare de plată, fizetési emlékeztető, fizetési felszólítás, opomena, opomin, maksemeeldetuletus, maksājuma atgādinājums, mokėjimo priminimas, напомняне за плащане, ödeme hatırlatması, ihtarname"),
        .creditNote: words(3, "facture d'avoir, note de crédit, factura rectificativa, nota de abono, nota de crédito, nota di credito, creditnota, creditfactuur, kreditnota, kreditfaktura, hyvityslasku, faktura korygująca, dobropis, opravný daňový doklad, notă de credit, factură storno, jóváíró számla, helyesbítő számla, odobrenje, kreeditarve, kredītrēķins, kreditinė sąskaita, кредитно известие, iade faturası, alacak dekontu"),
        .contract: words(2, "contrat, contratto, overeenkomst, contract, kontrakt, avtal, sopimus, umowa, smlouva, zmluva, szerződés, ugovor, pogodba, leping, līgums, sutartis, договор, sözleşme"),
        .statement: words(3, "relevé de compte, relevé bancaire, extracto bancario, extracto de cuenta, estado de cuenta, estratto conto, extrato bancário, extrato de conta, rekeningafschrift, rekeningoverzicht, kontoudtog, kontoutdrag, kontobesked, tiliote, wyciąg bankowy, wyciąg z rachunku, výpis z účtu, extras de cont, számlakivonat, bankszámlakivonat, bankovni izvadak, izvadak po računu, bančni izpisek, izpisek, kontoväljavõte, konta izraksts, banko išrašas, sąskaitos išrašas, банково извлечение, hesap özeti, hesap ekstresi"),
        .letter: words(1.5, "cher monsieur, chère madame, madame monsieur, madame, estimado, estimada, gentile, egregio, exmo, geachte, kære, hyvä, szanown, vážen, stimat, tisztelt, poštovan, spoštovan, lugupeetud, cienījam, gerbiam, уважаем")
            + words(1, "veuillez agréer, cordialement, atentamente, cordiali saluti, distinti saluti, atenciosamente, com os melhores cumprimentos, met vriendelijke groet, med venlig hilsen, bästa hälsningar, med vänliga hälsningar, ystävällisin terveisin, z poważaniem, s pozdravem, s pozdravom, cu stimă, üdvözlettel, s poštovanjem, lugupidamisega, pagarbiai, с уважение, saygılarımızla, saygılarımla"),
    ]

    private static func words(_ weight: Double, _ list: String) -> [(String, Double)] { list.components(separatedBy: ", ").map { (folded($0), weight) } }

    // MARK: Aussteller

    /// Rechtsformen hinter dem Namen, im Baltikum auch davor. Die Texterkennung verwechselt l, I und 1: „S.r.I.“ statt „S.r.l.“.
    static let legalForm = try! NSRegularExpression(pattern: #"^(?:(?:UAB|S[Il1]A|AS|MB)\s+["„”“«]?)?(.{2,60}?)["“”»]?[,]?\s+(SARL|S\.A\.R\.L\.|SASU?|S\.A\.S\.?|EURL|S\.?A\.?U?|S\.?L\.?U?|S\.\s?p\.\s?A\.|S[Pp]A|S\.?r\.?[lI1]\.?s?|SRL|S\.R\.L\.|L\.?da\.?|BV|B\.V\.|NV|N\.V\.|VOF|A/S|ApS|AB|Oyj?|OY|[Ss]p\.\s?z\s?o\.\s?o\.|s\.\s?r\.\s?o\.|a\.\s?s\.|Kft\.?|KFT\.?|Zrt\.?|Nyrt\.?|Bt\.?|d\.\s?o\.\s?o\.|d\.\s?d\.|O[ÜU]|AS|S[Il1]A|UAB|ЕООД|ООД|ЕАД|АД|A\.\s?[ŞS]\.?|(?:(?:San\.?|SAN\.?|T[ilI1]c\.?|T[İIl1]C\.?|ve|VE)\s+)*(?:Ltd|LTD)\.?\s*(?:[ŞS]t[ilI1]|[ŞS]T[İIl1])\.?)(?=$|[\s,.;:·•|&(\-"“”»])"#)
    static let leadingForm = try! NSRegularExpression(pattern: #"^(?:UAB|S[Il1]A|AS|MB)\s+["„”“«]?(.{2,60}?)["“”»]?$"#)

    static func companyName(in text: String) -> String? {
        for form in [legalForm, leadingForm] {
            if let match = form.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), let range = Range(match.range(at: 1), in: text) { return String(text[range]) }
        }
        return nil
    }

    static let recipient = folded(#"^(?:facturé à|adresse de (?:livraison|facturation)|destinataire|cliente?s?|facturar a|dirección de (?:envío|facturación)|destinatario|spett\.?(?:le)?|destinatário|morada de (?:entrega|faturação)|klant|factuuradres|afleveradres|kunde|kund|faktureringsadress|leveransadress|asiakas|toimitusosoite|laskutusosoite|nabywca|odbiorca|odběratel|odberateľ|cumpărător|vevő|kupac|kupec|naročnik|ostja|pircējs|pirkėjas|получател|клиент|sayın|müşteri|alıcı)(?![\p{L}])"#)

    /// Beschriftungen, hinter oder unter denen der Aussteller steht, auch auf Deutsch und Englisch.
    static let supplier = folded(#"^(?:lieferant|verkäufer|rechnungssteller|supplier|seller|vendor|fournisseur|vendeur|émetteur|proveedor|vendedor|emisor|fornitore|cedente|venditore|emittente|fornecedor|emitente|leverancier|verkoper|leverandør|sælger|leverantör|säljare|toimittaja|myyjä|sprzedawca|wystawca|dostawca|dodavatel|prodávající|dodávateľ|predávajúci|furnizor|vânzător|számlakibocsátó|kibocsátó|eladó|szolgáltató neve|prodavatelj|dobavljač|izdavatelj|prodajalec|dobavitelj|izdajatelj|müüja|tarnija|pārdevējs|piegādātājs|pakalpojuma sniedzējs|pardavėjas|tiekėjas|доставчик|продавач|satıcı)(?![\p{L}])"#)
    /// Fußzeilen wie „A számlát kiállító programot készítette: …“ nennen den Hersteller des Rechnungsprogramms.
    static let software = folded(#"\b(?:program|logiciel|software|szoftver|softver|ohjelm)"#)
    /// Zeile mit Postleitzahl und Ort: 2950 Vedbæk, 821 09 Bratislava, 00-950 Warszawa, LV-1010 Rīga.
    static let postalCode = #"^\s*(?:[A-Z]{1,2}-)?(?:\d{4,5}|\d{3}\s\d{2}|\d{2}-\d{3})\s+\p{L}{2}"#

    // MARK: Datum

    /// Monatsanfänge je Sprache; der längste passende zählt, damit etwa „července“ nicht als „červen“ gilt.
    private static let months: [String: [[String]]] = Dictionary(uniqueKeysWithValues: [
        ("fr", "janv, fév, mars, avr, mai, juin, juil, août, sept, oct, nov, déc"),
        ("es", "ene, feb, mar, abr, may, jun, jul, ago, sep|set, oct, nov, dic"),
        ("it", "gen, feb, mar, apr, mag, giu, lug, ago, set, ott, nov, dic"),
        ("pt", "jan, fev, mar, abr, mai, jun, jul, ago, set, out, nov, dez"),
        ("nl", "jan, feb, maart|mrt, apr, mei, juni|jun, juli|jul, aug, sep, okt, nov, dec"),
        ("da", "jan, feb, mar, apr, maj, jun, jul, aug, sep, okt, nov, dec"),
        ("sv", "jan, feb, mar, apr, maj, jun, jul, aug, sep, okt, nov, dec"),
        ("nb", "jan, feb, mar, apr, mai, jun, jul, aug, sep, okt, nov, des"),
        ("fi", "tammi, helmi, maalis, huhti, touko, kesä, heinä, elo, syys, loka, marras, joulu"),
        ("pl", "sty, lut, mar, kwi, maj, cze, lip, sie, wrz, paź, lis, gru"),
        ("cs", "led, únor, břez, dub, květ, červen|červn, červenec|července|červenci, srp, zář, říj, listop, pros"),
        ("sk", "jan, feb, mar, apr, máj, jún, júl, aug, sep, okt, nov, dec"),
        ("hu", "jan, feb, márc, ápr, máj, jún, júl, aug, szept, okt, nov, dec"),
        ("hr", "siječ, velj, ožuj, trav, svib, lip, srp, kolov, ruj, listop, studen, prosin"),
        ("sl", "jan, feb, mar, apr, maj, jun, jul, avg, sep, okt, nov, dec"),
        ("ro", "ian, feb, mar, apr, mai, iun, iul, aug, sept, oct, nov|noi, dec"),
        ("et", "jaan, veeb, märts, apr, mai, juuni, juuli, aug, sept, okt, nov, dets"),
        ("lv", "janv, feb, mart, apr, maij, jūn, jūl, aug, sept, okt, nov, dec"),
        ("lt", "saus, vasar, kov, bal, geg, birž, liep, rugpj, rugs, spal, lapkr, gruod"),
        ("bg", "януари, февр, март, апр, май, юни, юли, авг, септ, окт, ноем, дек"),
        ("tr", "ocak, şub, mart, nis, may, haz, tem, ağu, eyl, eki, kas, aral"),
    ].map { language, list in (language, list.components(separatedBy: ", ").map { $0.components(separatedBy: "|").map(folded) }) })
    /// Sprachen, die Apples Spracherkennung nicht kennt, melden sich als eine andere; deshalb folgen alle übrigen in fester Reihenfolge.
    private static let order = ["fr", "es", "it", "pt", "nl", "da", "sv", "fi", "pl", "cs", "sk", "hu", "ro", "sl", "et", "lv", "lt", "hr", "bg", "tr", "nb"]

    static func month(_ word: String, language: String) -> Int? {
        for candidate in [language] + order {
            let found = (months[candidate] ?? []).enumerated().flatMap { index, stems in stems.filter { word.hasPrefix($0) }.map { (index + 1, $0.count) } }
            if let best = found.max(by: { $0.1 < $1.1 }) { return best.0 }
        }
        return nil
    }

    static let dateLabel = folded(#"\b(?:date|fecha|data|datum|dato|dátum|datums|kuupäev|päiväys|päivämäärä|pvm|kelt|keltezés|дата|tarih)"#)
    static let issueDate = folded(#"\b(?:date de (?:la )?facture|date d'(?:émission|facturation)|(?:fecha|data) de (?:emisi[óo]n|emissão|expedición|la factura|factura)|data (?:della )?(?:fattura|emissione|documento)|data da fatura|factuurdatum|fakturadato|fakturadatum|laskun päiv|data (?:wystawienia|faktury|emiterii|facturii)|datum (?:vystavení|izdavanja|izdaje|računa)|dátum vystavenia|számla kelte|kiállítás|arve kuupäev|rēķina datums|sąskaitos data|дата на издаване|(?:fatura|düzenleme) tarihi)"#)
    static let otherDate = folded(#"échéance|limite|paiement|prélèvement|livraison|règlement|payée? le|valable|naissance|vencimiento|entrega|validez|válid[oa]|pagado|scaden|consegna|valid[oa]|pagato|vencimento|validade|pago em|verval|leverdatum|leverings|geldig|betaald|forfald|gyldig|betalt|förfall|leverans|giltig|betald|eräpäiv|toimitus|voimassa|maksettu|termin|płatnoś|dostaw|sprzedaży|ważn|zapłac|splatn|dodání|dodania|plnění|platnos|uhrazen|scaden|livrar|valabil|achitat|fizetési|határid|esedékes|teljesítés|érvényes|dospije|isporuk|vrijedi|zapadl|rok plačila|dobave|maksetähta|tarne|kehtiv|apmaks|piegād|derīg|apmokėti|terminas|pristatym|galioja|падеж|плащане|доставк|валид|son ödeme|vade|teslim|geçerli|doğum|p[ée]riod|perioad|időszak|razdobl|obdob|okres|laikotarp|jakso|kausi|период|dönem"#)

    /// Fristen: Fälligkeit, Gültigkeit, Lieferfrist, dazu Geburtsdaten. Bezahlt- und Lieferdaten fehlen hier, sie liegen nah am Belegdatum.
    static let deadline = folded(#"échéance|\blimite\b|valable|naissance|livraison prévue|vencimiento|validez|\bválid[oa]|nacimiento|entrega prevista|scaden|validità|nascita|consegna prevista|vencimento|validade|nascimento|verval|geldig|geboorte|forfald|gyldig|förfall|giltig|eräpäiv|voimassa|\btermin|ważn|splatn|\bplatnost|valabil|határid|esedékes|érvényes|dospije|vrijedi|zapadl|rok plačila|maksetähta|kehtiv|derīg|galioja|падеж|валид|son ödeme|\bvade|geçerli|doğum"#)
    /// Überschrift mit Nummer, hinter der das Belegdatum steht: „Facture n° 123 du 2 juillet 2015“, „Rechnung Nr. 123 vom 1.10.2018“.
    static let titleBeforeDate = folded(#"^(?:\p{L}*rechnung|facture|factura|fattura|fatura|factuur|faktura|faktúra|račun|avoir|invoice)\s*(?:n|č|br|št|#).{1,40}\s(?:vom|du|del|de|van|dne|zo dňa|z dnia|od|din|dated)\s*$"#)
    /// Als Überschrift einer Gutschrift, nicht als Verb: „Avoir AV-2017-0005“.
    static let avoir = #"^avoir\s+\S*\d"#

    /// Ausgeschriebene Daten in `text`, das schon durch `folded` gelaufen ist: Tag, Monat, Jahr und Fundstelle.
    static func dates(in text: String, language: String) -> [(day: Int?, month: Int?, year: Int?, range: Range<String.Index>)] {
        var result: [(day: Int?, month: Int?, year: Int?, range: Range<String.Index>)] = []
        // 15 de enero de 2027, 1er janvier 2027, 15. ledna 2027
        for match in text.matches(of: #/\b(\d{1,2})(?:er|º|°|\.)?\s*(?:de\s+)?(\p{L}{3,14})\.?,?\s+(?:de\s+|del\s+)?(\d{4})\b/#) { result.append((Int(match.1), month(String(match.2), language: language), Int(match.3), match.range)) }
        // 2027. január 15., 2027 m. sausio 15 d., 2027. gada 15. janvāris
        for match in text.matches(of: #/\b(\d{4})\.?\s+(?:m\.\s*)?(\p{L}{3,14})\.?\s+(\d{1,2})\b/#) { result.append((Int(match.3), month(String(match.2), language: language), Int(match.1), match.range)) }
        for match in text.matches(of: #/\b(\d{4})\.?\s+gada\s+(\d{1,2})\.?\s+(\p{L}{3,14})/#) { result.append((Int(match.2), month(String(match.3), language: language), Int(match.1), match.range)) }
        // 2027. 01. 15.
        for match in text.matches(of: #/\b(\d{4})\.\s?(\d{1,2})\.\s?(\d{1,2})\b/#) { result.append((Int(match.3), Int(match.2), Int(match.1), match.range)) }
        return result
    }
}
