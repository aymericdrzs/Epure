import Foundation
import Security

/// Un fichier ou dossier laissé hors de l'application.
struct Residue: Equatable {
    let path: String, size: UInt64
    /// Pourquoi il est seulement signalé, ou nil si Épure peut le retirer.
    let note: String?
    var removable: Bool { note == nil }
    static let password = "mot de passe demandé, à retirer dans le Finder", personal = "dossier personnel, à vérifier vous-même"
}

/// Ce qui permet de reconnaître les fichiers d'une app, lu avant de la retirer.
struct AppIdentity {
    var ids: Set<String> = [], names: Set<String> = [], groups: Set<String> = []
    var paths: [String] = []

    /// Noms de programme trop répandus pour désigner une app.
    private static let vague: Set<String> = ["app", "mac", "macos", "desktop", "client", "product", "electron", "launcher", "helper", "main", "applet", "droplet", "stable", "release", "java", "nwjs", "player", "editor", "browser"]

    init(apps: [String]) {
        paths = apps
        for a in apps {
            let info = NSDictionary(contentsOfFile: a + "/Contents/Info.plist"), file = ((a as NSString).lastPathComponent as NSString).deletingPathExtension
            let id = info?["CFBundleIdentifier"] as? String
            for n in [file, info?["CFBundleName"] as? String, info?["CFBundleDisplayName"] as? String, info?["CFBundleExecutable"] as? String, id?.split(separator: ".").last.map(String.init)] {
                let k = Installed.norm(n ?? ""); if k.count >= 3, !AppIdentity.vague.contains(k) { names.insert(k) }
            }
            if let i = id, i.contains(".") { ids.insert(i.lowercased()) }
            // Extensions, services et auxiliaires livrés dans l'app
            for d in ["PlugIns", "Extensions", "XPCServices", "Library/LoginItems", "Library/SystemExtensions", "Frameworks", "Helpers"] {
                for n in (try? FileManager.default.contentsOfDirectory(atPath: a + "/Contents/" + d)) ?? [] where ["appex", "xpc", "app", "systemextension"].contains((n as NSString).pathExtension) {
                    if let i = NSDictionary(contentsOfFile: "\(a)/Contents/\(d)/\(n)/Contents/Info.plist")?["CFBundleIdentifier"] as? String,
                       i.split(separator: ".").count >= 3, !Residues.isShared(i.lowercased()) { ids.insert(i.lowercased()) }   // Sparkle, Squirrel… ne sont pas à l'app
                }
            }
            groups.formUnion(AppIdentity.signedGroups(a))
        }
    }

    /// Dossiers partagés déclarés dans la signature de l'app.
    private static func signedGroups(_ app: String) -> [String] {
        var code: SecStaticCode?, info: CFDictionary?
        guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: app) as CFURL, [], &code) == errSecSuccess, let c = code,
              SecCodeCopySigningInformation(c, SecCSFlags(rawValue: kSecCSRequirementInformation), &info) == errSecSuccess else { return [] }
        let rights = (info as? [String: Any])?[kSecCodeInfoEntitlementsDict as String] as? [String: Any]
        return (rights?["com.apple.security.application-groups"] as? [String] ?? []).map { $0.lowercased() }
    }

    /// « com.editeur » : les deux premières parties de chaque identifiant.
    var vendors: Set<String> { Set(ids.map { $0.split(separator: ".").prefix(2).joined(separator: ".") }) }
}

/// Cherche dans les bibliothèques ce qu'une app a laissé, sans toucher à ce qu'une autre app utilise.
final class Residues {
    static let shared: [String] = ["com.apple", "com.facebook", "is.workflow", "org.cups", "com.breakpad", "org.swift", "com.crashlytics", "org.python", "com.segment",
                                   "org.sparkle-project", "com.github", "io.github", "org.chromium", "com.google.keystone", "com.electron", "net.java"]
    static func isShared(_ id: String) -> Bool { shared.contains { id == $0 || id.hasPrefix($0 + ".") } }

    private let home: String, system: String, others: [AppIdentity], otherNames: Set<String>, otherVendors: Set<String>, guardian: Engine

    /// `others` : toutes les autres apps présentes. `system` vaut « » ou un dossier factice pour les tests.
    init(home: String, system: String = "", others: [AppIdentity]) {
        self.home = home; self.system = system; self.others = others
        otherNames = others.reduce(into: []) { $0.formUnion($1.names) }
        otherVendors = others.reduce(into: []) { $0.formUnion($1.vendors) }
        guardian = Engine(home: home, root: home, prefix: "")
    }

    /// Un identifiant revient à l'app dont l'identifiant connu est le plus proche : « com.x.app.beta » n'est pas à « com.x.app » si les deux sont là.
    private func ownsID(_ id: String, _ a: AppIdentity) -> Bool {
        func best(_ ids: Set<String>) -> Int { ids.filter { id == $0 || id.hasPrefix($0 + ".") }.map { $0.count }.max() ?? 0 }
        let mine = best(a.ids), theirs = others.map { best($0.ids) }.max() ?? 0
        if mine > 0 || theirs > 0 { return mine > theirs }
        if Residues.isShared(id) { return false }
        // Dernière app de cet éditeur : ses autres traces partent avec elle.
        return ownsVendor(id, a)
    }
    private func ownsVendor(_ id: String, _ a: AppIdentity) -> Bool {
        let p = id.split(separator: ".")
        guard p.count >= 3 else { return false }
        let v = p.prefix(2).joined(separator: ".")
        return a.vendors.contains(v) && !otherVendors.contains(v) && !Residues.shared.contains(v)
    }

    private func ownsName(_ n: String, _ a: AppIdentity) -> Bool {
        let k = Installed.norm(n)
        if a.names.contains(k) { return !otherNames.contains(k) }
        // « UGREEN_Nas_Pro » pour « com.ugreen… » : même éditeur, dont aucune autre app n'est là.
        let brands = a.vendors.filter { !otherVendors.contains($0) && !Residues.shared.contains($0) }.compactMap { $0.split(separator: ".").last.map { Installed.norm(String($0)) } }
        return brands.contains { $0.count >= 5 && k.hasPrefix($0) } && !otherNames.contains { $0.hasPrefix(k) || k.hasPrefix($0) }
    }

    private static let suffixes = [".plist", ".savedstate", ".binarycookies", ".sfl2", ".sfl3", ".sfl4", ".log", ".bom"]
    /// « ABCDE12345.group.com.x.app.plist » → « com.x.app »
    private static func id(_ file: String) -> String? {
        var n = file.lowercased()
        for x in suffixes where n.hasSuffix(x) { n = String(n.dropLast(x.count)) }
        var c = n.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        if let t = c.first, t.count == 10, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), t.contains(where: { $0.isNumber }) { c.removeFirst() }
        if let g = c.first, g == "group" || g == "groups" { c.removeFirst() }
        guard c.count >= 2, !c.contains("") else { return nil }
        return c.joined(separator: ".")
    }

    private func size(_ p: String) -> UInt64? {
        var st = stat()
        guard lstat(p, &st) == 0, st.st_mode & S_IFMT != S_IFLNK else { return nil }
        guard st.st_mode & S_IFMT == S_IFDIR else { return UInt64(st.st_blocks) * 512 }
        var g = cs_progress()
        return cs_scan(p, .max, .max, &g, { _, _, _, _ in }, nil)
    }

    private static let byID = ["Application Support", "Application Scripts", "Caches", "Containers", "Preferences", "Preferences/ByHost", "Saved Application State", "HTTPStorages", "WebKit", "Cookies", "Logs", "LaunchAgents",
                               "SyncedPreferences", "Logs/DiagnosticReports"]
    private static let byName = ["Application Support", "Caches", "Logs"]
    private static let admin = ["Application Support", "Caches", "Preferences", "Logs", "LaunchAgents", "LaunchDaemons", "PrivilegedHelperTools", "Extensions"]
    private static let appleNames: Set<String> = ["apple", "caches", "crashreporter", "temp", "music", "tv", "dock", "adobe"]

    func find(_ a: AppIdentity) -> [Residue] {
        let fm = FileManager.default
        var out: [String: Residue] = [:]
        func list(_ d: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: d)) ?? []).filter { $0 != ".DS_Store" && $0 != ".localized" } }
        func add(_ p: String, _ inHome: Bool) {
            guard out[p] == nil, let s = size(p) else { return }
            out[p] = Residue(path: p, size: s, note: inHome && guardian.allowed(p) ? nil : Residue.password)
        }
        for (base, dirs, inHome) in [(home + "/Library", Residues.byID, true), (system + "/Library", Residues.admin, false)] {
            for d in dirs {
                let dir = base + "/" + d
                for n in list(dir) {
                    let named = Residues.byName.contains(d) && !Residues.appleNames.contains(Installed.norm(n)) && ownsName(n, a)
                    if named || Residues.id(n).map({ ownsID($0, a) }) == true { add(dir + "/" + n, inHome); continue }
                    if d == "Logs/DiagnosticReports", let app = n.split(whereSeparator: { $0 == "-" || $0 == "_" }).first, a.names.contains(Installed.norm(String(app))), !otherNames.contains(Installed.norm(String(app))) { add(dir + "/" + n, inHome); continue }
                    // Lancement automatique d'un programme qui se trouve dans l'app
                    if d.hasPrefix("Launch"), let j = NSDictionary(contentsOfFile: dir + "/" + n), let exe = j["Program"] as? String ?? (j["ProgramArguments"] as? [String])?.first,
                       a.paths.contains(where: { exe.hasPrefix($0 + "/") }) { add(dir + "/" + n, inHome); continue }
                    // Rangé sous le nom de l'éditeur : « Google/Chrome », « Blackmagic Design/DaVinci Resolve »
                    guard Residues.byName.contains(d), a.vendors.contains(where: { $0.split(separator: ".").last.map { Installed.norm(String($0)) } == Installed.norm(n) }) else { continue }
                    let kids = list(dir + "/" + n), mine = kids.filter { a.names.contains(Installed.norm($0)) && !otherNames.contains(Installed.norm($0)) }
                    if !kids.isEmpty && mine.count == kids.count { add(dir + "/" + n, inHome) } else { mine.forEach { add(dir + "/" + n + "/" + $0, inHome) } }
                }
            }
        }
        // Dossiers partagés : déclarés par l'app et par aucune autre, ou à son identifiant
        let taken = others.reduce(into: Set<String>()) { $0.formUnion($1.groups) }
        for d in ["Group Containers", "Application Scripts"] {
            for n in list(home + "/Library/" + d) {
                let low = n.lowercased(), i = Residues.id(n) ?? ""
                if taken.contains(low) || Residues.isShared(i) { continue }
                if a.groups.contains(low) || ownsID(i, a) { add("\(home)/Library/\(d)/\(n)", true) }
            }
        }
        for n in list(system + "/Users/Shared") where ownsName(n, a) && !Residues.appleNames.contains(Installed.norm(n)) { add(system + "/Users/Shared/" + n, false) }
        // Hors des bibliothèques, un dossier au nom de l'app peut contenir vos fichiers : seulement signalé.
        for (d, hidden) in [("", false), ("", true), ("/.config", false), ("/Documents", false), ("/Music", false), ("/Movies", false), ("/Pictures", false)] {
            for n in list(home + d) where n.hasPrefix(".") == hidden && a.names.contains(Installed.norm(n)) && !otherNames.contains(Installed.norm(n)) {
                let p = home + d + "/" + n
                if out[p] == nil, let s = size(p) { out[p] = Residue(path: p, size: s, note: Residue.personal) }
            }
        }
        return out.values.sorted { ($0.size, $1.path) > ($1.size, $0.path) }
    }
}
