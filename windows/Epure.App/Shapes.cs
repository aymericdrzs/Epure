using System.Globalization;
using System.Windows;
using System.Windows.Data;
using System.Windows.Media;

namespace Epure.Ui;

/// <summary>Coins entièrement arrondis, quelle que soit la hauteur du bouton.</summary>
public sealed class Pill : IValueConverter
{
    public object Convert(object value, Type type, object parameter, CultureInfo culture) => new CornerRadius(value is double h && h > 0 ? h / 2 : 0);
    public object ConvertBack(object value, Type type, object parameter, CultureInfo culture) => throw new NotSupportedException();
}

public abstract class Gauge : FrameworkElement
{
    private static DependencyProperty Property<T>(string name, T initial)
        => DependencyProperty.Register(name, typeof(T), typeof(Gauge), new FrameworkPropertyMetadata(initial, FrameworkPropertyMetadataOptions.AffectsRender));
    public static readonly DependencyProperty ValueProperty = Property("Value", 0.0);
    public static readonly DependencyProperty FillProperty = Property<Brush?>("Fill", null);
    public static readonly DependencyProperty TrackProperty = Property<Brush?>("Track", null);
    public double Value { get => (double)GetValue(ValueProperty); set => SetValue(ValueProperty, Math.Clamp(value, 0, 1)); }
    public Brush? Fill { get => (Brush?)GetValue(FillProperty); set => SetValue(FillProperty, value); }
    public Brush? Track { get => (Brush?)GetValue(TrackProperty); set => SetValue(TrackProperty, value); }
}

/// <summary>L'anneau de l'icône devenu jauge : l'arc est la part occupée, le point marque la place libre.</summary>
public sealed class Ring : Gauge
{
    protected override void OnRender(DrawingContext d)
    {
        const double w = 15; double r = Math.Min(ActualWidth, ActualHeight) / 2 - w / 2 - 1; var c = new Point(ActualWidth / 2, ActualHeight / 2);
        if (r <= 0) return;
        d.DrawEllipse(null, new Pen(Track, w), c, r, r);
        if (Value < 0.005) return;
        var pen = new Pen(Fill, w) { StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round };
        Point At(double degrees) { var a = degrees * Math.PI / 180; return new Point(c.X + Math.Cos(a) * r, c.Y - Math.Sin(a) * r); }
        // Comme sur l'icône : l'arc part du haut et tourne vers la gauche.
        var sweep = Math.Min(Value, 0.999) * 360; var g = new StreamGeometry();
        using (var x = g.Open()) { x.BeginFigure(At(90), false, false); x.ArcTo(At(90 + sweep), new Size(r, r), 0, sweep > 180, SweepDirection.Counterclockwise, true, false); }
        d.DrawGeometry(null, pen, g);
        double gap = (1 - Value) * 360, cap = w / r * 180 / Math.PI;
        if (gap > cap * 2.6) d.DrawEllipse(Fill, null, At(90 - gap / 2), w / 2, w / 2);
    }
}

/// <summary>Barre d'avancement fine.</summary>
public sealed class Bar : Gauge
{
    protected override void OnRender(DrawingContext d)
    {
        double h = ActualHeight, r = h / 2;
        d.DrawRoundedRectangle(Track, null, new Rect(0, 0, ActualWidth, h), r, r);
        if (Value > 0) d.DrawRoundedRectangle(Fill, null, new Rect(0, 0, Math.Max(h, ActualWidth * Value), h), r, r);
    }
}
