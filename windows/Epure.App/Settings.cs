using System.IO;
using System.Text.Json;

namespace Epure.Ui;

/// <summary>Préférences d'affichage. Un fichier absent ou abîmé rend les valeurs de départ.</summary>
public sealed class Settings(string path)
{
    private sealed record Stored(bool Proportions = true);
    private Stored now = Read(path);

    /// <summary>Montrer la part de chaque type de fichier dans « Disque dur ».</summary>
    public bool Proportions { get => now.Proportions; set { now = now with { Proportions = value }; Save(); } }

    private static Stored Read(string path)
    {
        try { return JsonSerializer.Deserialize<Stored>(File.ReadAllBytes(path)) ?? new(); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException) { return new(); }
    }
    private void Save()
    {
        try { Directory.CreateDirectory(Path.GetDirectoryName(path)!); Disk.WriteSafely(path, JsonSerializer.SerializeToUtf8Bytes(now)); }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }        // la préférence vaudra pour cette fois seulement
    }
}
