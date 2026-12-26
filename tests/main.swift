import Foundation
// Tests sur une arborescence factice : aucun fichier réel n'est touché.
let fm = FileManager.default
let tmp = String(cString: realpath(NSTemporaryDirectory(), nil)!) + "/epure-\(UUID().uuidString)"
let home = tmp + "/Users/test"
var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "ok   " : "ÉCHEC", what); if !ok { failures += 1 } }
func put(_ rel: String, kb: Int) {
    let p = home + "/" + rel
    try! fm.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    try! Data(repeating: 1, count: kb * 1024).write(to: URL(fileURLWithPath: p))
}
let sup = "Library/Application Support/"
put("Library/Caches/com.foo.bar/a", kb: 100)
put("Library/Caches/CloudKit/a", kb: 100)
put(sup + "Notion/Partitions/n/Code Cache/a", kb: 100)
put(sup + "Notion/data", kb: 400)
put(sup + "Disparue/GPUCache/a", kb: 100)
put(sup + "Disparue/save", kb: 100)
put(sup + "Truc/Cache/precieux", kb: 20)
put(sup + "MobileSync/Backup/ABC/blob", kb: 300)
put(sup + "Steam/steamapps/common/Jeu/a", kb: 300)
put(sup + "Steam/steamapps/common/Autre/a", kb: 300)
try! "\"AppState\"\n{\n\t\"installdir\"\t\t\"Jeu\"\n}".write(toFile: home + "/" + sup + "Steam/steamapps/appmanifest_1.acf", atomically: true, encoding: .utf8)
put(sup + "Autre/reglages", kb: 100)
put("GameHub/Gros/a", kb: 300)
put("Documents/film.mov", kb: 600)
put("Documents/X.photoslibrary/film.mov", kb: 600)
put("Precieux/garde", kb: 10)
put(".Trash/vieux", kb: 100)
try! fm.createSymbolicLink(atPath: home + "/.Trash/lien", withDestinationPath: home + "/Precieux")
try! fm.createSymbolicLink(atPath: home + "/Library/Caches/lien", withDestinationPath: home + "/Precieux")
try! fm.linkItem(atPath: home + "/GameHub/Gros/a", toPath: home + "/GameHub/Gros/b")
put("Library/Containers/com.partie.outil/Data/x", kb: 40)
put("Library/Group Containers/ABCDE12345.group.com.partie.outil/x", kb: 40)
put("Library/Preferences/com.partie.outil.plist", kb: 4)
put("Library/Preferences/com.partie.outil.helper.plist", kb: 4)
put(sup + "Outil/x", kb: 40)
put("Library/Preferences/com.verdure.desktop.plist", kb: 4); put(sup + "VERDURE_Nas_Pro/x", kb: 4)
put("Library/Preferences/fr.editeur.Seul.plist", kb: 4)
put("Library/Preferences/com.valvesoftware.autre.plist", kb: 4)
put("Library/Preferences/com.apple.finder.plist", kb: 4)
put("Library/Preferences/com.ailleurs.app.plist", kb: 4)
put("Library/HTTPStorages/com.ailleurs.app/x", kb: 4)
put("Library/Group Containers/group.com.isole.famille/x", kb: 40)
func agent(_ id: String, _ exe: String) {
    put("Library/LaunchAgents/\(id).plist", kb: 1)
    NSDictionary(dictionary: ["Label": id, "ProgramArguments": [exe]]).write(toFile: home + "/Library/LaunchAgents/\(id).plist", atomically: true)
}
agent("com.partie.outil.agent", "/Applications/Absente.app/x"); agent("org.cli.present", "/bin/ls")

var apps = Installed(); apps.known = { $0 == "com.ailleurs.app" }; apps.add(name: "Notion", id: "notion.id"); apps.add(name: "Maquette", id: "com.maquette.Desktop"); apps.add(name: "Steam", id: "com.valvesoftware.steam")
let e = Engine(home: home, root: tmp, prefix: "", scale: 1024)
let r = e.scan(installed: apps)
e.progress.pointee.cancel = true
let again = e.scan(installed: apps)
check(again.scanned == r.scanned && again.items.count == r.items.count, "analyse complète après une interruption")
func find(_ n: String, _ c: Category) -> Item? { r.items.first { $0.name.contains(n) && $0.category == c } }

let du = Process(), pipe = Pipe()
du.executableURL = URL(fileURLWithPath: "/usr/bin/du"); du.arguments = ["-skx", tmp]; du.standardOutput = pipe
try! du.run(); du.waitUntilExit()
let duKB = UInt64(String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!.split(separator: "\t")[0])!
check(r.scanned / 1024 == duKB, "total identique à du (\(r.scanned / 1024) / \(duKB) Ko), liens physiques comptés une fois")
check(find("com.foo.bar", .caches)?.safety == .safe, "cache détecté")
check(!r.items.contains { $0.name == "CloudKit" }, "CloudKit épargné")
check(find("Notion", .caches)?.paths.first?.hasSuffix("Code Cache") == true, "cache interne seul, pas les données")
check(find("Notion", .info) != nil && find("Notion", .leftovers) == nil, "données d'app installée non supprimables")
check(find("Disparue", .leftovers)?.safety == .check && find("Disparue", .caches) == nil, "reste d'app, sans doublon")
check(!r.items.contains { $0.paths.contains { $0.hasSuffix("Truc/Cache") } }, "dossier « Cache » ambigu ignoré")
check(find("Autre", .leftovers) == nil, "app installée par Steam reconnue")
let res = find("Outil", .leftovers)
check(res?.paths.count == 6 && res?.safety == .check, "résidus réunis en un élément (\(res?.paths.count ?? 0) emplacements)")
check(res?.bulk == false && find("Disparue", .leftovers)?.bulk == false, "données d'app jamais cochées en masse")
check(r.items.contains { $0.category == .leftovers && $0.paths.contains { $0.hasSuffix("com.verdure.desktop.plist") } && $0.paths.contains { $0.hasSuffix("VERDURE_Nas_Pro") } }, "« com.x.desktop » n'appartient pas à une autre app « .desktop »")
check(find("Seul", .leftovers)?.bulk == true, "simples préférences cochables en masse")
let all = r.items.filter { $0.category == .leftovers }.flatMap { $0.paths }
check(!all.contains { $0.contains("valvesoftware") }, "éditeur encore installé protégé")
check(!all.contains { $0.contains("com.apple") }, "préférences Apple protégées")
check(!all.contains { $0.contains("ailleurs") }, "app installée ailleurs protégée")
check(!all.contains { $0.contains("isole") }, "groupe partagé isolé ignoré")
check(!all.contains { $0.contains("org.cli") }, "agent dont le programme existe protégé")
check(Engine.identifier("ABCDE12345.group.com.a.b") == ["com", "a", "b"] && Engine.identifier("notion.id") == nil && Engine.identifier("Data Dumps") == nil, "lecture des identifiants")
check(find("Appareil", .backups)?.safety == .check, "sauvegarde iPhone à vérifier")
check(find("Jeu", .games)?.paths.count == 2, "jeu et sa fiche Steam")
check(find("Gros", .files) != nil && find("film.mov", .files)?.paths.count == 1, "gros fichiers")
check(!r.items.contains { $0.paths.contains { $0.contains("photoslibrary/") } }, "intérieur de photothèque ignoré")

for bad in [home, home + "/Library", home + "/Library/Caches", home + "/Documents", home + "/Library/../Documents/film.mov",
            "/System/x/y", home + "/Library/Caches/lien", home + "/Library/Caches/lien/garde", home + "/Library/Caches/", tmp] {
    check(!e.allowed(bad), "refusé : " + bad.replacingOccurrences(of: tmp, with: ""))
}
check(!e.remove(find("Notion", .info)!, permanently: true).isEmpty, "suppression d'un élément informatif refusée")
check(e.remove(find("com.foo.bar", .caches)!, permanently: true).isEmpty && !fm.fileExists(atPath: home + "/Library/Caches/com.foo.bar"), "cache supprimé")
check(e.remove(find("Notion", .caches)!, permanently: true).isEmpty && fm.fileExists(atPath: home + "/" + sup + "Notion/data"), "données Notion intactes")
check(e.remove(res!, permanently: true).isEmpty && !res!.paths.contains { fm.fileExists(atPath: $0) } && fm.fileExists(atPath: home + "/Library/Preferences/com.valvesoftware.autre.plist"), "résidus supprimés, reste intact")
check(e.remove(find("Jeu", .games)!, permanently: true).isEmpty && fm.fileExists(atPath: home + "/" + sup + "Steam/steamapps/common/Autre/a"), "autre jeu intact")
check(e.remove(find("corbeille", .trash)!, permanently: false).isEmpty && (try! fm.contentsOfDirectory(atPath: home + "/.Trash")).isEmpty, "corbeille vidée")
check(fm.fileExists(atPath: home + "/Precieux/garde"), "cible d'un lien symbolique intacte")
testSorter(tmp + "/tri")
testDisk(tmp + "/disque")
testPurge(tmp + "/epuration")
testApps(tmp + "/applis")
testProfiles(tmp + "/profils")
testShared()
try? fm.removeItem(atPath: tmp)
print(failures == 0 ? "TOUT PASSE" : "\(failures) échec(s)"); exit(failures == 0 ? 0 : 1)
