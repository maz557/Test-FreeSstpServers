using System.ComponentModel;
using System.IO;
using System.Runtime.CompilerServices;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace TestFreeSstpServers.Gui;

/// <summary>One row of a results CSV, with typed fields for sorting.</summary>
public sealed class ResultRow : INotifyPropertyChanged
{
    private bool _isSelected;
    private bool _isInstallable;
    private string _eligibilityReason = "";

    public bool IsSelected
    {
        get => _isSelected;
        set { if (_isSelected != value) { _isSelected = value; OnPropertyChanged(); } }
    }

    /// <summary>True only for a confirmed new-server result with a download sample.</summary>
    public bool IsInstallable
    {
        get => _isInstallable;
        set { if (_isInstallable != value) { _isInstallable = value; OnPropertyChanged(); } }
    }

    public string EligibilityReason
    {
        get => _eligibilityReason;
        set { if (_eligibilityReason != value) { _eligibilityReason = value; OnPropertyChanged(); } }
    }

    /// <summary>True when the row came from a new-server results CSV (not an existing-profile export).</summary>
    public bool IsNewServerResult { get; init; }

    public string Host { get; init; } = "";
    public string Country { get; init; } = "";
    public string Status { get; init; } = "";
    public double? DownloadMbps { get; init; }
    public double? VPNLatencyMs { get; init; }
    public double? SelectionScore { get; init; }
    public string VPNPublicIP { get; init; } = "";
    public double? PurityScore { get; init; }
    public string PurityGrade { get; init; } = "";
    public string IpNetworkType { get; init; } = "";
    public string Flags { get; init; } = "";
    public string Ipv6LeakStatus { get; init; } = "";
    public string DnsLeakStatus { get; init; } = "";

    /// <summary>Every CSV column, for the detail pane.</summary>
    public IReadOnlyDictionary<string, string> AllFields { get; init; } =
        new Dictionary<string, string>();

    public event PropertyChangedEventHandler? PropertyChanged;
    private void OnPropertyChanged([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
}

/// <summary>Persisted GUI settings. Never contains the API key.</summary>
public sealed class GuiSettings
{
    public string ScriptPath { get; set; } = "";
    public string PwshPath { get; set; } = "";
    public string Source { get; set; } = "Clipboard"; // Clipboard|Primary|VpnGateOnly|FinalFallbackOnly
    public string PortMode { get; set; } = "Non443";  // All|443|Non443
    public int MaxServers { get; set; } = 30;
    public string RankMode { get; set; } = "Balanced"; // Speed|Balanced|Latency|Clean|BalancedClean
    public int SaveCount { get; set; } = 3;
    public bool IpQualityCheck { get; set; }
    public string IpQualityProvider { get; set; } = "Basic"; // Basic|IPQS
    public int IpQualityTopN { get; set; } = 10;
    public int MinPurityScore { get; set; }
    public bool LeakCheck { get; set; }
    public int SpeedSamples { get; set; } = 1;
    public int ConnectTimeoutSec { get; set; } = 150;
    public string ExtraArguments { get; set; } = "";
}

public static class SettingsStore
{
    private static string Dir => Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
        "TestFreeSstpServers");
    private static string SettingsFile => Path.Combine(Dir, "gui-settings.json");
    private static string KeyFile => Path.Combine(Dir, "ipqs-api-key.dpapi");

    public static GuiSettings Load()
    {
        try
        {
            if (File.Exists(SettingsFile))
                return JsonSerializer.Deserialize<GuiSettings>(File.ReadAllText(SettingsFile))
                       ?? new GuiSettings();
        }
        catch { /* corrupted settings fall back to defaults */ }
        return new GuiSettings();
    }

    public static void Save(GuiSettings settings)
    {
        Directory.CreateDirectory(Dir);
        File.WriteAllText(SettingsFile,
            JsonSerializer.Serialize(settings, new JsonSerializerOptions { WriteIndented = true }));
    }

    /// <summary>Stores the API key encrypted with DPAPI (current user). Never plaintext.</summary>
    public static void SaveApiKey(string key)
    {
        Directory.CreateDirectory(Dir);
        if (string.IsNullOrWhiteSpace(key))
        {
            if (File.Exists(KeyFile)) File.Delete(KeyFile);
            return;
        }
        var cipher = ProtectedData.Protect(
            Encoding.UTF8.GetBytes(key.Trim()), null, DataProtectionScope.CurrentUser);
        File.WriteAllText(KeyFile, Convert.ToBase64String(cipher));
    }

    public static string LoadApiKey()
    {
        try
        {
            if (!File.Exists(KeyFile)) return "";
            var cipher = Convert.FromBase64String(File.ReadAllText(KeyFile).Trim());
            return Encoding.UTF8.GetString(
                ProtectedData.Unprotect(cipher, null, DataProtectionScope.CurrentUser));
        }
        catch { return ""; }
    }
}
