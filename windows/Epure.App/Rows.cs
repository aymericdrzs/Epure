using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Windows.Input;

namespace Epure.Ui;

public sealed class Act(Action run) : ICommand
{
    public event EventHandler? CanExecuteChanged { add { } remove { } }
    public bool CanExecute(object? parameter) => true;
    public void Execute(object? parameter) => run();
}

/// <summary>Une ligne de liste : en-tête de catégorie ou élément.</summary>
public sealed class Row : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    internal void Tell(string name) => PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));

    public bool IsHeader { get; init; }
    public bool Checkable { get; init; }
    /// <summary>Faux si aucune ligne de la liste ne se coche : la colonne des cases disparaît.</summary>
    public bool Slot { get; internal set; } = true;
    public string Title { get; init; } = "";
    public string Detail { get; init; } = "";
    public string Size { get; init; } = "";
    public string Badge { get; init; } = "";
    /// <summary>Part du total, de 0 à 1, montrée par une barre. Nulle : pas de barre.</summary>
    public double? Share { get; init; }
    /// <summary>La plus grande part, seule en vert.</summary>
    public bool Leads { get; init; }
    public string Glyph { get; init; } = "";
    public string? Path { get; init; }
    public ICommand? Reveal { get; init; }
    /// <summary>Action propre à la ligne, avec son bouton.</summary>
    public ICommand? Do { get; init; }
    public string DoText { get; init; } = "";
    public ICommand? Flip { get; internal set; }
    internal Section? Of;
    /// <summary>Prévient le modèle quand l'utilisateur coche ou décoche.</summary>
    internal Action<bool>? Picked;

    internal bool? State;
    public bool? Checked
    {
        get => State;
        set
        {
            if (Of == null) return;
            if (IsHeader) Of.PickAll(State != true);         // à moitié cochée : un clic coche tout
            else { State = value == true; Picked?.Invoke(State == true); }
            Of.Refresh();
        }
    }
    public bool Expanded => Of?.Open ?? true;
}

/// <summary>Une catégorie et ses éléments, repliable.</summary>
public sealed class Section
{
    public Row Header { get; }
    public List<Row> Items { get; }
    public bool Open { get; private set; }
    internal RowList? List;

    public Section(string title, string glyph, string size, List<Row> items, bool open = true)
    {
        Items = items; Open = open;
        Header = new Row { IsHeader = true, Title = $"{title}  ({items.Count:N0})", Glyph = glyph, Size = size, Checkable = items.Exists(i => i.Checkable), Of = this };
        Header.Flip = new Act(() => List?.Flip(this));
        foreach (var i in items) i.Of = this;
        Refresh();
    }

    internal void PickAll(bool on)
    {
        foreach (var i in Items) if (i.Checkable) { i.State = on; i.Picked?.Invoke(on); i.Tell(nameof(Row.Checked)); }
    }

    internal void Refresh()
    {
        var all = Items.Where(i => i.Checkable).ToList(); var on = all.Count(i => i.State == true);
        Header.State = on == 0 ? false : on == all.Count ? true : null;
        Header.Tell(nameof(Row.Checked)); List?.Changed?.Invoke();
    }

    internal void Turn() { Open = !Open; Header.Tell(nameof(Row.Expanded)); }
}

public sealed class RowList : ObservableCollection<Row>
{
    /// <summary>Appelé après chaque changement de coche.</summary>
    public Action? Changed;

    public void Fill(IEnumerable<Section> sections)
    {
        Clear(); var all = sections.ToList(); var slot = all.Exists(s => s.Header.Checkable);
        foreach (var s in all) { s.List = this; s.Header.Slot = slot; s.Items.ForEach(i => i.Slot = slot); Add(s.Header); if (s.Open) foreach (var i in s.Items) Add(i); }
    }

    internal void Flip(Section s)
    {
        var at = IndexOf(s.Header) + 1; s.Turn();
        if (s.Open) for (var i = 0; i < s.Items.Count; i++) Insert(at + i, s.Items[i]);
        else for (var i = s.Items.Count - 1; i >= 0; i--) RemoveAt(at + i);
    }
}
