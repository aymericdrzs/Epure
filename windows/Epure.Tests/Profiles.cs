namespace Epure.Tests;

internal static class Profiles
{
    public static void Run(string dir)
    {
        foreach (var f in new[] { "01_ECOLE/01_PROJETS/01_AFFICHE THEATRE/x.psd", "02_PORTFOLIO/GRAND VOYAGE/Adobe Premiere Pro Auto-Save/a.prproj", "02_PORTFOLIO/GRAND VOYAGE/SON DESIGN.logicx/a", "03_DOCUMENTS/FACTURES/a.pdf",
                                  "04_BOITIER/FOURNEE/100ABCDE/1.arw", "04_BOITIER/FOURNEE/2.arw", "05_BIBLIO/TYPOTHÈQUE/a.otf", "05_BIBLIO/FILMS/a.mkv", "05_BIBLIO/FOND D'ÉCRAN/a.jpg", "09_MEME/a.jpg", "10_PROJETS/VOILE/a.ai",
                                  "12_STAGES 2027/STUDIO BLEU/a.pdf", "Livret/Document fonts/a.otf", "Livret/Links/a.jpg", "SORTIE 26\uF02B10/a.jpg", ".cache/x", "$RECYCLE.BIN/x" }) T.Put(dir, "A/" + f);
        foreach (var f in new[] { "03_DOCUMENTS/TICKETS/a.pdf", "11_CV/a.pdf", "11_CV/CV 2026/a.pdf", "13_STUDIOS/23 RUE HAUTE/a.pdf", "02_PORTFOLIO/GRAND VOYAGE/PHOTOS/a.jpg", "02_PORTFOLIO/GRAND VOYAGE/z.nef",
                                  "02_PORTFOLIO/GRAND VOYAGE/1.png", "02_PORTFOLIO/GRAND VOYAGE/2.png", "02_PORTFOLIO/GRAND VOYAGE/3.png", "03_documents/x/a.pdf" }) T.Put(dir, "B/" + f);
        var p = Profile.CopyOf([Path.Combine(dir, "A"), Path.Combine(dir, "B")], "Disques");
        T.Same(p.Shelves.Select(s => s.Path),
            ["01_ECOLE", "01_ECOLE/01_PROJETS", "01_ECOLE/01_PROJETS/01_AFFICHE THEATRE", "02_PORTFOLIO", "02_PORTFOLIO/GRAND VOYAGE", "02_PORTFOLIO/GRAND VOYAGE/PHOTOS", "03_DOCUMENTS", "03_DOCUMENTS/FACTURES", "03_DOCUMENTS/TICKETS", "03_DOCUMENTS/x",
             "04_BOITIER", "04_BOITIER/FOURNEE", "04_BOITIER/FOURNEE/100ABCDE", "05_BIBLIO", "05_BIBLIO/FILMS", "05_BIBLIO/FOND D'ÉCRAN", "05_BIBLIO/TYPOTHÈQUE", "09_MEME", "10_PROJETS", "10_PROJETS/VOILE", "11_CV", "11_CV/CV 2026",
             "12_STAGES 2027", "12_STAGES 2027/STUDIO BLEU", "13_STUDIOS", "13_STUDIOS/23 RUE HAUTE", "SORTIE 26-10"], $"arborescence copiée, deux disques réunis, même ordre que sur Mac ({p.Shelves.Count} dossiers)");

        foreach (var f in new[] { "police.otf", "cool wallpaper.png", "funny meme.jpg", "Facture_EDF.pdf", "cours.pdf", "clip.mp4", "affiche_theatre_v2.psd", "grand voyage affiche.png", "logo.ai", "DSC1.arw", "x.nef", "CV Camille.pdf",
                                  "cv 2026 camille.pdf", "23 rue haute.pdf", "Studio Bleu - lettre de motivation.pdf", "vacances.jpg", "Fournée 3/1.nef", "Voile/plan.psd", "02_PORTFOLIO/ancien.png", "101NCD80/1.arw" }) T.Put(dir, "Vrac/" + f);
        var vrac = Path.Combine(dir, "Vrac"); var to = T.Plan(vrac, p);
        foreach (var (n, f) in new (string, string)[]
                 {
                     ("police.otf", "05_BIBLIO/TYPOTHÈQUE"), ("cool wallpaper.png", "05_BIBLIO/FOND D'ÉCRAN"), ("funny meme.jpg", "09_MEME"), ("Facture_EDF.pdf", "03_DOCUMENTS/FACTURES"), ("cours.pdf", "03_DOCUMENTS"), ("clip.mp4", "05_BIBLIO/FILMS"),
                     ("affiche_theatre_v2.psd", "01_ECOLE/01_PROJETS/01_AFFICHE THEATRE"), ("grand voyage affiche.png", "02_PORTFOLIO/GRAND VOYAGE"), ("logo.ai", "10_PROJETS"), ("DSC1.arw", "04_BOITIER"), ("CV Camille.pdf", "11_CV"),
                     ("cv 2026 camille.pdf", "11_CV/CV 2026"), ("23 rue haute.pdf", "13_STUDIOS/23 RUE HAUTE"), ("Studio Bleu - lettre de motivation.pdf", "12_STAGES 2027"), ("Voile", "10_PROJETS/VOILE"),
                 }) T.Check(to.GetValueOrDefault(n) == f, $"copie de disque : {n} → {to.GetValueOrDefault(n) ?? "reste en place"}");
        T.Check(new[] { "x.nef", "vacances.jpg", "Fournée 3", "02_PORTFOLIO", "101NCD80" }.All(n => !to.ContainsKey(n)), "sans place dans le profil, ou lot de carte photo : reste où il est");
        var fresh = Path.Combine(dir, "Neuf"); Directory.CreateDirectory(fresh);
        var made = Sorter.CreateTree(p, fresh);
        T.Check(made is { Created: 27, Errors.Count: 0 } && Sorter.CreateTree(p, fresh).Created == 0, $"dossiers vides créés ({made.Created}), une seule fois");

        // Archives de bureau par date
        var desk = Path.Combine(dir, "Bureau");
        T.Put(desk, "Rapport.docx", date: "2025-02-03"); T.Put(desk, "Facture 2024-12-31.pdf", date: "2026-01-05"); T.Put(desk, "scan_20260301_1012.pdf", date: "2026-05-05"); T.Put(desk, "ref 20991231.xlsx", date: "2026-10-31"); T.Put(desk, "photo.jpg");
        T.Put(desk, "2024/01 Janvier/a.pdf"); T.Put(desk, "Dossier client/a.pdf", date: "2025-06-10"); T.Put(desk, "Dossier client/b.docx", date: "2025-07-01");
        var month = T.Plan(desk, Profile.Builtin("bureau-mois")); var week = Profile.Builtin("bureau-semaine"); var weeks = T.Plan(desk, week);
        T.Same(month.OrderBy(x => x.Key, StringComparer.Ordinal).Select(x => $"{x.Key} → {x.Value}"),
            ["Dossier client → 2025/07 Juillet", "Facture 2024-12-31.pdf → 2024/12 Décembre", "Rapport.docx → 2025/02 Février", "ref 20991231.xlsx → 2026/10 Octobre", "scan_20260301_1012.pdf → 2026/03 Mars"], "bureautique, année et mois");
        T.Check(weeks["Rapport.docx"] == "2025/02 Février/Du 03 au 09 (semaine 6)" && weeks["Facture 2024-12-31.pdf"] == "2024/12 Décembre/Du 30 au 31 (semaine 1)", "bureautique, semaines");
        var before = T.Tree(desk); var (j, errors) = Sorter.Run(Sorter.Plan(Sorter.Read(desk, week), week), desk, _ => { });
        T.Check(errors.Count == 0 && Sorter.Plan(Sorter.Read(desk, week), week).Count == 0, "un second rangement ne trouve plus rien");
        T.Check(Sorter.Undo(j).Count == 0, "annulation sans erreur"); T.Same(T.Tree(desk), before, "annulation à l'identique");

        // Enregistrement
        var file = Path.Combine(dir, "r", "profils.json"); var s = new ProfileStore(file);
        s.Save(p); s.Select(p.Id, false); var mine = Profile.Builtin("epure"); mine.Shelves.RemoveAt(mine.Shelves.Count - 1); s.Save(mine);
        var t = new ProfileStore(file);
        T.Check(t.All.Count == 5 && t.Current(false).Same(p) && t.Current(true).Same(mine), "profils relus, un choix pour Téléchargements et un pour les disques");
        T.Check(Profile.Builtin("epure").Shelves.Count == mine.Shelves.Count + 1, "modifier un profil ne change pas l'original");
        t.Save(Profile.Builtin("epure")); t.Delete(p.Id);
        T.Check(t.All.Count == 4 && t.Current(false).Id == "epure" && t.Current(true).Same(Profile.Builtin("epure")), "profil supprimé, profil d'origine rétabli");
        File.WriteAllText(file, "{\"downloads\":\"etudes\",\"others\":\"X\",\"saved\":[{\"id\":\"X\",\"name\":\"Venu d'un Mac\",\"kind\":\"mirror\",\"dates\":0,\"shelves\":[{\"path\":\"Où ?\",\"exts\":[\"pdf\"],\"words\":[],\"wallpaper\":false}]}]}");
        var mac = new ProfileStore(file).Current(false); T.Put(dir, "Mac/a.pdf");
        T.Check(mac.Name == "Venu d'un Mac" && T.Plan(Path.Combine(dir, "Mac"), mac)["a.pdf"] == "Où -", "profil venu d'un Mac lu, nom interdit sous Windows adapté");
        File.WriteAllText(file, "abîmé"); _ = new ProfileStore(file);
        T.Check(File.Exists(Path.Combine(dir, "r", "profils.illisible.json")), "fichier de profils abîmé mis de côté, jamais écrasé");
    }
}
