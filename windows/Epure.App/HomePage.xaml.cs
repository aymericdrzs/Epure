using System.IO;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace Epure.Ui;

public partial class HomePage : UserControl
{
    private readonly MainWindow host;
    private readonly Env env;

    public HomePage(MainWindow host, Env env)
    {
        this.host = host; this.env = env;
        InitializeComponent();
        try
        {
            var (total, free) = env.SystemDrive();
            Gauge.Value = total > 0 ? 1 - (double)free / total : 0;
            Free.Text = Say.Size(free); Total.Text = "libres sur " + Say.Size(total);
            AutomationProperties.SetName(Gauge, $"{Free.Text} {Total.Text}");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Total.Text = "Disque illisible"; }
    }

    private void OnDownloads(object sender, RoutedEventArgs e) => host.OpenSort(env.Downloads);
    private void OnFolder(object sender, RoutedEventArgs e) => host.PickAndSort();
    private void OnDisk(object sender, RoutedEventArgs e) => host.OpenDisk();
    private void OnClean(object sender, RoutedEventArgs e) => host.OpenClean();
    private void OnRemove(object sender, RoutedEventArgs e) => host.OpenRemove();
}
