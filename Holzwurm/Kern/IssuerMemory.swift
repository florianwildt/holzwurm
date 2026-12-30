import Foundation

/// Merkt sich, welchen Namen der Nutzer einem Unternehmen gegeben hat, und findet ihn auf dem nächsten Beleg wieder.
/// Kennungen wie USt-IdNr., Telefonnummer oder Internetadresse zählen am meisten. Fehlen sie, helfen der Kopf des Belegs
/// und der Name, den die Erkennung vorgeschlagen hatte.
enum IssuerMemory {
    /// Eine Kennung, die auf Belegen verschiedener Unternehmen steht, etwa die eigene USt-IdNr. des Nutzers.
    private static let shared = ""

    // MARK: Lernen

    /// `suggestion` ist der Name, den die Regeln ohne Gelerntes vorschlagen; nil, wenn er nichts über den Aussteller sagt.
    static func learn(_ issuer: String, suggestion: String?, from lines: [TextLine], into known: inout DocumentReader.KnownIssuers) {
        let keys = marks(lines), heads = headKeys(lines), former = majority(keys, in: known)
        // Eine einzige Kennung kann die des Nutzers sein. Dann muss auch der Kopf zum bisherigen Namen gehören.
        let isRenamed = keys.count > 1 || heads.contains { known[$0] == former }
        for key in keys {
            guard let old = known[key], old != issuer else { known[key] = issuer; continue }
            // Gehört der Beleg nach den übrigen Kennungen zu demselben Unternehmen, hat es nur einen neuen Namen bekommen.
            if old != shared { known[key] = isRenamed && old == former ? issuer : shared }
        }
        if let suggestion { known[nameKey(suggestion)] = DocumentReader.simplified(suggestion) == DocumentReader.simplified(issuer) ? nil : issuer }
        for key in heads { known[key] = issuer }
    }

    // MARK: Wiederfinden

    /// Der gelernte Name, wenn die meisten Kennungen des Belegs zu ihm gehören.
    static func name(for lines: [TextLine], in known: DocumentReader.KnownIssuers) -> String? { known.isEmpty ? nil : majority(marks(lines), in: known) }

    /// Schwächere Hinweise: ein schon einmal berichtigter Vorschlag, der Kopf des Belegs oder eine einzelne Kennung.
    static func hint(for lines: [TextLine], suggestion: String?, isSure: Bool, in known: DocumentReader.KnownIssuers) -> (name: String, isSure: Bool)? {
        guard !known.isEmpty else { return nil }
        let keys = marks(lines).filter { known[$0] != shared }
        if let suggestion, let name = known[nameKey(suggestion)] { return (name, keys.isEmpty) }
        guard !isSure else { return nil }
        if keys.isEmpty { return majority(headKeys(lines), in: known).map { ($0, true) } }
        // Eine einzelne bekannte Kennung kann auch dem Empfänger gehören und hilft nur, wenn es sonst keinen Vorschlag gibt.
        return suggestion == nil ? keys.compactMap { known[$0] }.first.map { ($0, false) } : nil
    }

    /// Der Name, dem mehr als die Hälfte der Kennungen zugeordnet ist.
    private static func majority(_ keys: [String], in known: DocumentReader.KnownIssuers) -> String? {
        let own = keys.filter { known[$0] != shared }
        let votes = Dictionary(grouping: own.compactMap { known[$0] }) { $0 }.mapValues(\.count)
        guard let best = votes.max(by: { $0.value < $1.value }), best.value * 2 > own.count else { return nil }
        return best.key
    }

    // MARK: Merkmale

    private static func nameKey(_ name: String) -> String { "name:" + DocumentReader.simplified(name) }

    /// Zeilen ganz oben, die auf jedem Beleg des Unternehmens gleich sind: Name, Werbespruch, Straße.
    private static func headKeys(_ lines: [TextLine]) -> [String] {
        let isForeign = ForeignWords.language(of: lines) != nil
        let head = lines.indices.filter { index in
            let line = lines[index], text = line.text
            return line.box.midY < 0.15 && line.box.width > line.box.height && text.filter(\.isLetter).count >= 5 && text.filter(\.isNumber).count <= 5 && !text.hasSuffix(":")
                && !DocumentReader.isKeyword(text, isForeign: isForeign) && !DocumentReader.isAddressee(index, in: lines, isForeign: isForeign)
        }
        return Array(Set(head.prefix(4).map { "head:" + DocumentReader.simplified(lines[$0].text) }))
    }

    private static func marks(_ lines: [TextLine]) -> [String] {
        // „Ihre USt-IdNr.“ ist die des Empfängers.
        let lines = lines.filter { ForeignWords.folded($0.text).firstMatch(of: recipientNumber) == nil }
        var result = Set(DocumentReader.fingerprints(lines))
        for line in lines {
            let text = ForeignWords.folded(line.text)
            for match in text.matches(of: phone) { let number = match.1.filter(\.isNumber); if number.count >= 8 { result.insert("tel:" + number.suffix(8)) } }
            for match in text.matches(of: register) { let number = match.1.filter(\.isNumber); if number.count >= 5 { result.insert("id:" + number) } }
            let compact = line.text.uppercased().filter { !$0.isWhitespace && $0 != "." }
            // „NL 1234.56.789 B01“ steht mal mit, mal ohne Abstände.
            let joined = line.text.uppercased().replacing(#/[\s.]+(?=B?\d)/#, with: "")
            for match in joined.matches(of: vat) where !result.contains(String(match.1)) { result.insert(String(match.1)) }
            for match in compact.matches(of: iban) { result.insert(String(match.1)) }
        }
        return result.sorted()
    }

    nonisolated(unsafe) private static let recipientNumber = #/\b(?:ihre?|your|customer|client|kunden?)\b[^\d]{0,12}(?:ust|umsatz|mwst|steuer|uid|vat|tax|tva)/#
    /// Text ohne Akzente, siehe `ForeignWords.folded`.
    nonisolated(unsafe) private static let phone = #/(?:\btel|\bfon|\bphone|\btlf|\bpuh|тел)\p{L}*\s?[.:]*\s*(\+?\(?\d[\d\s()\/.\-]{6,20}\d)/#
    /// Handelsregister-, Steuer- und Unternehmensnummern mit ihrer Beschriftung.
    nonisolated(unsafe) private static let register = #/\b(?:hrb|hra|steuer-?\s?n(?:r|ummer)|fn|uid|siret|siren|nif|nipc|cif|partita iva|p\.?\s?iva|codice fiscale|kvk|cvr|org\.?\s?-?nr|orgnr|y-tunnus|nip|regon|krs|ico|dic|cui|adoszam\p{L}*|cegjegyzekszam|oib|maticna|davcna|registrikood|reg\.?\s?(?:kood|nr)|imones kodas|pvm kodas|еик|булстат|vkn|vergi no|mersis|abn|acn|nzbn|gstin?|crn)\b[^\d\n]{0,14}(\d[\d\s.\-\/]{4,20}\d)/#
    nonisolated(unsafe) private static let vat = #/\b((?:ATU\d{8}|BE[01]\d{9}|BG\d{9,10}|CY\d{8}[A-Z]|CZ\d{8,10}|DK\d{8}|EE\d{9}|EL\d{9}|ES[A-Z\d]\d{7}[A-Z\d]|FI\d{8}|FR[A-Z\d]{2}\d{9}|HR\d{11}|HU\d{8}|IE\d[A-Z\d]\d{5}[A-Z]{1,2}|IT\d{11}|LT(?:\d{9}|\d{12})|LU\d{8}|LV\d{11}|MT\d{8}|NL\d{9}B\d{2}|PL\d{10}|PT\d{9}|RO\d{6,10}|SE\d{12}|SI\d{8}|SK\d{10}))\b/#
    nonisolated(unsafe) private static let iban = #/IBAN[^A-Z\d]{0,3}([A-Z]{2}\d{2}[A-Z\d]{11,30})/#
}
