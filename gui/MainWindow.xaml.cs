using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Security.Principal;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Data;
using Microsoft.Win32;

namespace TestFreeSstpServers.Gui;

public partial class MainWindow : Window
{
    private enum GuiAction { TestNew, VerifyExisting, ReportOnly, ListExisting, InstallSelected }

    private readonly GuiSettings _settings;
    private readonly ObservableCollection<ResultRow> _results = new();
    private ICollectionView? _resultsView;
    private Process? _process;
    private DateTime _runStartedAt;
    private GuiAction _currentAction;
    private bool _running;
    private string _pendingSelectionCsv = "";

    public MainWindow()
    {
        InitializeComponent();
        _settings = SettingsStore.Load();
        _resultsView = CollectionViewSource.GetDefaultView(_results);
        _resultsView.Filter = FilterResultRow;
        ResultsGrid.ItemsSource = _resultsView;
        LoadSettingsIntoUi();
        Closing += (_, _) => SaveSettingsFromUi();
        Loaded += (_, _) => LoadInitialResults();
    }

    // ---------- settings ----------

    private void LoadSettingsIntoUi()
    {
        SelectCombo(SourceCombo, _settings.Source);
        SelectCombo(PortCombo, _settings.PortMode);
        SelectCombo(RankCombo, _settings.RankMode);
        SelectCombo(ProviderCombo, _settings.IpQualityProvider);
        MaxServersBox.Text = _settings.MaxServers.ToString();
        SaveCountBox.Text = _settings.SaveCount.ToString();
        IpQualityCheckBox.IsChecked = _settings.IpQualityCheck;
        LeakCheckBox.IsChecked = _settings.LeakCheck;
        var savedScript = _settings.ScriptPath;
        if (savedScript.Length > 0 && File.Exists(savedScript) &&
            string.Equals(Path.GetFileName(savedScript), "Test-FreeSstpServers_v16_1.ps1",
                StringComparison.OrdinalIgnoreCase))
        {
            // Prefer the version-neutral script when old settings still point
            // at the compatibility shim.
            var mainScript = Path.Combine(Path.GetDirectoryName(savedScript) ?? "",
                "Test-FreeSstpServers.ps1");
            if (File.Exists(mainScript)) savedScript = mainScript;
        }
        ScriptPathBox.Text = savedScript.Length > 0 && File.Exists(savedScript)
            ? savedScript : DiscoverScript() ?? "";
        PwshPathBox.Text = _settings.PwshPath.Length > 0
            ? _settings.PwshPath : DiscoverPwsh() ?? "pwsh.exe";
        IpQualityTopNBox.Text = _settings.IpQualityTopN.ToString();
        MinPurityBox.Text = _settings.MinPurityScore.ToString();
        SpeedSamplesBox.Text = _settings.SpeedSamples.ToString();
        ConnectTimeoutBox.Text = _settings.ConnectTimeoutSec.ToString();
        ExtraArgsBox.Text = _settings.ExtraArguments;
        ApiKeyBox.Password = SettingsStore.LoadApiKey();
    }

    private void SaveSettingsFromUi()
    {
        _settings.Source = ComboTag(SourceCombo);
        _settings.PortMode = ComboTag(PortCombo);
        _settings.RankMode = ComboTag(RankCombo);
        _settings.IpQualityProvider = ComboTag(ProviderCombo);
        _settings.MaxServers = ParseInt(MaxServersBox.Text, 30);
        _settings.SaveCount = Math.Clamp(ParseInt(SaveCountBox.Text, 3), 0, 20);
        _settings.IpQualityCheck = IpQualityCheckBox.IsChecked == true;
        _settings.LeakCheck = LeakCheckBox.IsChecked == true;
        _settings.ScriptPath = ScriptPathBox.Text.Trim();
        _settings.PwshPath = PwshPathBox.Text.Trim();
        _settings.IpQualityTopN = Math.Max(1, ParseInt(IpQualityTopNBox.Text, 10));
        _settings.MinPurityScore = Math.Clamp(ParseInt(MinPurityBox.Text, 0), 0, 100);
        _settings.SpeedSamples = Math.Clamp(ParseInt(SpeedSamplesBox.Text, 1), 1, 5);
        _settings.ConnectTimeoutSec = Math.Clamp(ParseInt(ConnectTimeoutBox.Text, 150), 10, 300);
        _settings.ExtraArguments = ExtraArgsBox.Text.Trim();
        SettingsStore.Save(_settings);
        SettingsStore.SaveApiKey(ApiKeyBox.Password);
    }

    // ---------- discovery ----------

    private static string? DiscoverScript()
    {
        var roots = new[]
        {
            AppContext.BaseDirectory,
            Directory.GetCurrentDirectory(),
            Path.Combine(AppContext.BaseDirectory, ".."),
            Path.Combine(AppContext.BaseDirectory, "..", ".."),
        };
        foreach (var root in roots)
        {
            try
            {
                var dir = Path.GetFullPath(root);
                if (!Directory.Exists(dir)) continue;
                var exact = Path.Combine(dir, "Test-FreeSstpServers.ps1");
                if (File.Exists(exact)) return exact;
                var any = Directory.GetFiles(dir, "Test-FreeSstpServers*.ps1")
                    .OrderByDescending(File.GetLastWriteTime).FirstOrDefault();
                if (any != null) return any;
            }
            catch { /* keep searching */ }
        }
        return null;
    }

    private static string? DiscoverPwsh()
    {
        var candidates = new[]
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles),
                "PowerShell", "7", "pwsh.exe"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86),
                "PowerShell", "7", "pwsh.exe"),
        };
        return candidates.FirstOrDefault(File.Exists);
    }

    private void BrowseScript_Click(object sender, RoutedEventArgs e)
    {
        var dialog = new OpenFileDialog
        {
            Filter = "PowerShell script (*.ps1)|*.ps1|All files (*.*)|*.*",
            Title = "Select Test-FreeSstpServers script",
        };
        if (dialog.ShowDialog(this) == true) ScriptPathBox.Text = dialog.FileName;
    }

    // ---------- actions ----------

    private void TestNewButton_Click(object sender, RoutedEventArgs e) => _ = RunAsync(GuiAction.TestNew);
    private void VerifyButton_Click(object sender, RoutedEventArgs e) => _ = RunAsync(GuiAction.VerifyExisting);
    private void ReportOnlyButton_Click(object sender, RoutedEventArgs e) => _ = RunAsync(GuiAction.ReportOnly);
    private void ListButton_Click(object sender, RoutedEventArgs e) => _ = RunAsync(GuiAction.ListExisting);
    private void InstallSelectedButton_Click(object sender, RoutedEventArgs e) => _ = RunAsync(GuiAction.InstallSelected);

    private void OnlyInstallableCheckBox_Changed(object sender, RoutedEventArgs e)
    {
        if (_resultsView is null) return;
        _resultsView.Refresh();
        UpdateSelectionUi();
    }

    private void SelectTopNButton_Click(object sender, RoutedEventArgs e)
    {
        SaveSettingsFromUi();
        ApplyEligibility();
        _resultsView?.Refresh();
        foreach (var row in _results) row.IsSelected = false;
        var eligible = GetEligibleRows();
        var count = Math.Clamp(_settings.SaveCount, 0, 20);
        IEnumerable<ResultRow> ordered = _settings.RankMode is "Clean" or "BalancedClean"
            ? eligible.OrderByDescending(r => r.SelectionScore ?? -1.0)
                      .ThenByDescending(r => r.DownloadMbps ?? double.MinValue)
            : eligible.OrderByDescending(r => r.DownloadMbps ?? double.MinValue)
                      .ThenByDescending(r => r.SelectionScore ?? -1.0);
        foreach (var row in ordered.Take(count)) row.IsSelected = true;
        AppendLog(count == 0
            ? "Auto-select top 0: nothing selected."
            : $"Selected the top {Math.Min(count, eligible.Count)} of {eligible.Count} eligible row(s) using {_settings.RankMode} ranking.");
        UpdateSelectionUi();
    }

    private void ClearSelectionButton_Click(object sender, RoutedEventArgs e)
    {
        foreach (var row in _results) row.IsSelected = false;
        UpdateSelectionUi();
    }

    private void CancelButton_Click(object sender, RoutedEventArgs e)
    {
        try
        {
            if (_process is { HasExited: false })
            {
                AppendLog("Cancelling: terminating the script process tree. " +
                          "Verify no temporary VPN profile remains connected.");
                _process.Kill(entireProcessTree: true);
            }
        }
        catch (Exception ex) { AppendLog("Cancel failed: " + ex.Message); }
    }

    private List<string> BuildArguments(GuiAction action)
    {
        var args = new List<string>();
        switch (action)
        {
            case GuiAction.TestNew:
                switch (_settings.Source)
                {
                    case "Clipboard": args.Add("-UseClipboard"); break;
                    case "VpnGateOnly": args.Add("-ExtraSourceOnly"); break;
                    case "FinalFallbackOnly": args.Add("-FinalFallbackOnly"); break;
                }
                args.AddRange(new[]
                {
                    "-PortMode", _settings.PortMode,
                    "-MaxServers", _settings.MaxServers.ToString(),
                    "-RankMode", _settings.RankMode,
                    // Two-phase flow: testing never installs profiles.
                    "-AddBestVpnCount", "0",
                    "-SpeedSamples", _settings.SpeedSamples.ToString(),
                    "-ConnectTimeoutSec", _settings.ConnectTimeoutSec.ToString(),
                });
                break;
            case GuiAction.InstallSelected:
                args.AddRange(new[] { "-InstallSelectionCsv", _pendingSelectionCsv });
                if (_settings.IpQualityCheck && _settings.MinPurityScore > 0)
                {
                    args.AddRange(new[] { "-MinPurityScore", _settings.MinPurityScore.ToString() });
                }
                break;
            case GuiAction.VerifyExisting:
                args.AddRange(new[] { "-VerifyExisting", "-KeepBestExisting" });
                break;
            case GuiAction.ReportOnly:
                args.AddRange(new[] { "-VerifyExisting", "-ReportOnly" });
                break;
            case GuiAction.ListExisting:
                args.Add("-ListExisting");
                break;
        }

        if (action != GuiAction.ListExisting && action != GuiAction.InstallSelected)
        {
            if (_settings.IpQualityCheck)
            {
                args.AddRange(new[]
                {
                    "-IpQualityCheck",
                    "-IpQualityProvider", _settings.IpQualityProvider,
                    "-IpQualityTopN", _settings.IpQualityTopN.ToString(),
                    "-MinPurityScore", _settings.MinPurityScore.ToString(),
                });
            }
            if (_settings.LeakCheck) args.Add("-LeakCheck");
        }
        return args;
    }

    private async Task RunAsync(GuiAction action)
    {
        if (_process is { HasExited: false })
        {
            MessageBox.Show(this, "A test is already running.", "Test-FreeSstpServers");
            return;
        }
        SaveSettingsFromUi();

        List<ResultRow>? selectedRows = null;
        if (action == GuiAction.InstallSelected)
        {
            ApplyEligibility();
            _resultsView?.Refresh();
            selectedRows = _results.Where(r => r.IsInstallable && r.IsSelected).ToList();
            if (selectedRows.Count == 0)
            {
                MessageBox.Show(this,
                    "Select at least one eligible row first (confirmed server with a download measurement).",
                    "Test-FreeSstpServers", MessageBoxButton.OK, MessageBoxImage.Information);
                return;
            }
        }

        var script = ScriptPathBox.Text.Trim();
        if (!File.Exists(script))
        {
            MessageBox.Show(this,
                "Script not found. Set its path under Advanced.\n" + script,
                "Test-FreeSstpServers", MessageBoxButton.OK, MessageBoxImage.Warning);
            return;
        }
        if (action != GuiAction.ListExisting && !IsAdministrator())
        {
            if (!OfferElevation()) return;
        }
        // Deletion safety: the GUI never answers the script's confirmation.
        // Removal workflows run in a visible console where the user reads the
        // summary and types YES themselves; a typed-YES dialog here is only
        // an additional explicit gate before that console opens.
        if (action == GuiAction.VerifyExisting && !ConfirmRemovalWorkflow())
            return;

        if (action == GuiAction.InstallSelected && selectedRows != null)
        {
            try
            {
                _pendingSelectionCsv = WriteSelectionCsv(selectedRows);
                AppendLog($"Selected {selectedRows.Count} eligible row(s) for installation.");
            }
            catch (Exception ex)
            {
                MessageBox.Show(this, ex.Message, "Test-FreeSstpServers",
                    MessageBoxButton.OK, MessageBoxImage.Error);
                return;
            }
        }

        _currentAction = action;
        _runStartedAt = DateTime.Now;
        SetRunning(true);
        var args = BuildArguments(action);
        var extra = _settings.ExtraArguments;
        AppendLog($"> {Path.GetFileName(script)} {string.Join(' ', args)}" +
                  (extra.Length > 0 ? " [extra arguments]" : ""));

        var psi = new ProcessStartInfo
        {
            FileName = PwshPathBox.Text.Trim().Length > 0 ? PwshPathBox.Text.Trim() : "pwsh.exe",
            WorkingDirectory = Path.GetDirectoryName(script) ?? AppContext.BaseDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        psi.ArgumentList.Add("-NoProfile");
        psi.ArgumentList.Add("-ExecutionPolicy");
        psi.ArgumentList.Add("Bypass");
        psi.ArgumentList.Add("-File");
        psi.ArgumentList.Add(script);
        foreach (var a in args) psi.ArgumentList.Add(a);
        foreach (var a in SplitArguments(extra)) psi.ArgumentList.Add(a);

        if (action != GuiAction.InstallSelected &&
            _settings.IpQualityCheck && _settings.IpQualityProvider == "IPQS")
        {
            var key = ApiKeyBox.Password.Trim();
            if (key.Length == 0)
            {
                AppendLog("IPQS selected but no API key entered; the script may report INCONCLUSIVE.");
            }
            else
            {
                // Key travels via environment only: never on the command line,
                // never in the log, never in CSV.
                psi.Environment["SSTP_IPQS_API_KEY"] = key;
            }
        }

        if (action != GuiAction.VerifyExisting)
        {
            // Hidden runs have no console for Read-Host prompts: let the script
            // take its documented defaults or fail fast with a clear log line.
            // The removal-capable VerifyExisting action keeps its visible console.
            psi.Environment["SSTP_NON_INTERACTIVE"] = "1";
        }

        try
        {
            if (action == GuiAction.VerifyExisting)
            {
                // Visible console: the script's own summary + typed YES stay
                // fully in the user's hands. Output is not redirected.
                // UseShellExecute stays false so the SSTP_IPQS_API_KEY
                // environment variable reaches the child process.
                psi.CreateNoWindow = false;
                psi.RedirectStandardOutput = false;
                psi.RedirectStandardError = false;
                psi.StandardOutputEncoding = null;
                psi.StandardErrorEncoding = null;
                AppendLog("Removal-capable workflow runs in a separate console window. " +
                          "Nothing is deleted unless you type YES there.");
            }

            _process = Process.Start(psi)
                       ?? throw new InvalidOperationException("Could not start PowerShell.");
            TaskCompletionSource<bool>? stdoutDone = null;
            TaskCompletionSource<bool>? stderrDone = null;
            if (action != GuiAction.VerifyExisting)
            {
                stdoutDone = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                stderrDone = new TaskCompletionSource<bool>(TaskCreationOptions.RunContinuationsAsynchronously);
                var outDone = stdoutDone;
                var errDone = stderrDone;
                _process.OutputDataReceived += (_, e) =>
                {
                    if (e.Data == null) outDone.TrySetResult(true); else AppendLog(e.Data);
                };
                _process.ErrorDataReceived += (_, e) =>
                {
                    if (e.Data == null) errDone.TrySetResult(true); else AppendLog(e.Data);
                };
                _process.BeginOutputReadLine();
                _process.BeginErrorReadLine();
            }
            await _process.WaitForExitAsync();
            if (stdoutDone != null && stderrDone != null)
            {
                // Drain all redirected output before logging the exit code.
                await Task.WhenAll(stdoutDone.Task, stderrDone.Task);
            }
            AppendLog($"Process exited with code {_process.ExitCode}.");
            if (action == GuiAction.InstallSelected)
            {
                StatusText.Text = "Install finished - see log";
            }
            else
            {
                LoadNewestResults(action);
            }
        }
        catch (Exception ex)
        {
            AppendLog("Failed to run: " + ex.Message);
            MessageBox.Show(this, ex.Message, "Test-FreeSstpServers",
                MessageBoxButton.OK, MessageBoxImage.Error);
        }
        finally
        {
            _process?.Dispose();
            _process = null;
            if (_pendingSelectionCsv.Length > 0)
            {
                try { if (File.Exists(_pendingSelectionCsv)) File.Delete(_pendingSelectionCsv); }
                catch { /* temp cleanup is best effort */ }
                _pendingSelectionCsv = "";
            }
            SetRunning(false);
        }
    }

    private bool ConfirmRemovalWorkflow()
    {
        var box = new TextBox { Margin = new Thickness(0, 8, 0, 8) };
        var dialog = new Window
        {
            Title = "Confirm removal-capable workflow",
            Owner = this,
            Width = 460,
            Height = 230,
            WindowStartupLocation = WindowStartupLocation.CenterOwner,
            ResizeMode = ResizeMode.NoResize,
        };
        var panel = new StackPanel { Margin = new Thickness(14) };
        panel.Children.Add(new TextBlock
        {
            TextWrapping = TextWrapping.Wrap,
            Text = "This workflow can remove existing VPN profiles. It will open in a " +
                   "console window; the script shows a summary and deletes nothing " +
                   "unless you type YES there. The GUI never answers that prompt.\n\n" +
                   "Type YES to open the console:",
        });
        panel.Children.Add(box);
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
        var ok = new Button { Content = "Open console", IsEnabled = false };
        var cancel = new Button { Content = "Cancel", IsCancel = true };
        box.TextChanged += (_, _) => ok.IsEnabled = box.Text == "YES";
        ok.Click += (_, _) => { dialog.DialogResult = true; dialog.Close(); };
        buttons.Children.Add(ok);
        buttons.Children.Add(cancel);
        panel.Children.Add(buttons);
        dialog.Content = panel;
        return dialog.ShowDialog() == true;
    }

    private static bool IsAdministrator()
    {
        using var identity = WindowsIdentity.GetCurrent();
        return new WindowsPrincipal(identity).IsInRole(WindowsBuiltInRole.Administrator);
    }

    private bool OfferElevation()
    {
        var answer = MessageBox.Show(this,
            "This operation changes Windows VPN/RAS state and needs Administrator rights.\n\n" +
            "Relaunch this GUI as Administrator?",
            "Test-FreeSstpServers", MessageBoxButton.YesNo, MessageBoxImage.Question);
        if (answer != MessageBoxResult.Yes) return false;
        try
        {
            var exe = Environment.ProcessPath
                      ?? throw new InvalidOperationException("Cannot locate GUI executable.");
            Process.Start(new ProcessStartInfo
            {
                FileName = exe,
                UseShellExecute = true,
                Verb = "runas",
            });
            Application.Current.Shutdown();
        }
        catch (Exception ex)
        {
            MessageBox.Show(this, "Elevation failed: " + ex.Message, "Test-FreeSstpServers",
                MessageBoxButton.OK, MessageBoxImage.Warning);
        }
        return false; // the elevated instance takes over
    }

    // ---------- results ----------

    private IEnumerable<string> ResultDirectories()
    {
        var dirs = new[]
        {
            Path.GetDirectoryName(ScriptPathBox.Text.Trim()) ?? "",
            Directory.GetCurrentDirectory(),
        };
        return dirs.Where(d => d.Length > 0 && Directory.Exists(d)).Distinct();
    }

    private void LoadInitialResults()
    {
        var patterns = new[]
        {
            "sstp_test_results_*.csv",
            "sstp_existing_profile_check_*.csv",
            "sstp_existing_profiles_*.csv",
        };
        try
        {
            var newest = ResultDirectories()
                .SelectMany(d => patterns.SelectMany(p => Directory.GetFiles(d, p)))
                .Select(f => new FileInfo(f))
                .OrderByDescending(f => f.LastWriteTime)
                .FirstOrDefault();
            if (newest != null) LoadRowsFromFile(newest);
        }
        catch (Exception ex)
        {
            AppendLog("Could not scan for previous results: " + ex.Message);
        }
    }

    private void LoadNewestResults(GuiAction action)
    {
        var patterns = action switch
        {
            GuiAction.TestNew => new[] { "sstp_test_results_*.csv" },
            GuiAction.ListExisting => new[] { "sstp_existing_profiles_*.csv" },
            _ => new[] { "sstp_existing_profile_check_*.csv" },
        };
        var candidates = ResultDirectories()
            .SelectMany(d => patterns.SelectMany(p => Directory.GetFiles(d, p)))
            .Select(f => new FileInfo(f))
            .OrderByDescending(f => f.LastWriteTime)
            .ToList();
        var file = candidates.FirstOrDefault(f => f.LastWriteTime >= _runStartedAt.AddSeconds(-5))
                   ?? candidates.FirstOrDefault();
        if (file == null)
        {
            AppendLog("No results CSV found.");
            return;
        }
        LoadRowsFromFile(file);
    }

    private void LoadRowsFromFile(FileInfo file)
    {
        try
        {
            var rows = CsvParser.Parse(file.FullName).Select(CsvParser.ToResultRow).ToList();
            _results.Clear();
            foreach (var row in rows)
            {
                row.PropertyChanged += ResultRow_PropertyChanged;
                _results.Add(row);
            }
            ApplyEligibility();
            var eligibleCount = GetEligibleRows().Count;
            if (rows.Count > 0 && eligibleCount == 0 && OnlyInstallableCheckBox.IsChecked == true)
            {
                // Existing-profile exports and all-failed runs contain no
                // installable row: show the rows instead of an empty table.
                OnlyInstallableCheckBox.IsChecked = false;
            }
            _resultsView?.Refresh();
            if (_results.Count > 0) ResultsGrid.SelectedIndex = 0;
            UpdateSelectionUi();
            AppendLog($"Loaded {rows.Count} rows from {file.Name} ({eligibleCount} installable).");
            StatusText.Text = $"{rows.Count} rows ({eligibleCount} installable) - {file.Name}";
        }
        catch (Exception ex)
        {
            AppendLog("Could not read results CSV: " + ex.Message);
        }
    }

    private void ResultRow_PropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(ResultRow.IsSelected)) UpdateSelectionUi();
    }

    private bool FilterResultRow(object obj) =>
        obj is ResultRow row && (OnlyInstallableCheckBox.IsChecked != true || row.IsInstallable);

    private List<ResultRow> GetEligibleRows() => _results.Where(r => r.IsInstallable).ToList();

    private void ApplyEligibility()
    {
        foreach (var row in _results)
        {
            string reason;
            if (!row.IsNewServerResult)
            {
                reason = "Not a new-server results row.";
            }
            else if (!string.Equals(row.Status, "WORKING_TUNNEL_AND_INTERNET", StringComparison.Ordinal))
            {
                reason = "Not confirmed for installation: " + (row.Status.Length > 0 ? row.Status : "no status");
            }
            else if (!(row.DownloadMbps > 0))
            {
                reason = "No usable download measurement.";
            }
            else if (_settings.IpQualityCheck && _settings.MinPurityScore > 0 &&
                     (row.PurityScore is null || row.PurityScore < _settings.MinPurityScore))
            {
                reason = $"Purity score is below MinPurityScore {_settings.MinPurityScore}.";
            }
            else
            {
                reason = "Confirmed with download measurement - eligible to install.";
            }
            var eligible = reason.StartsWith("Confirmed", StringComparison.Ordinal);
            row.IsInstallable = eligible;
            row.EligibilityReason = reason;
            if (!eligible) row.IsSelected = false;
        }
    }

    private void UpdateSelectionUi()
    {
        var eligible = GetEligibleRows();
        var selected = eligible.Count(r => r.IsSelected);
        SelectionSummaryText.Text = $"{selected} selected of {eligible.Count} eligible";
        InstallSelectedButton.IsEnabled = !_running && selected > 0;
        SelectTopNButton.IsEnabled = !_running && eligible.Count > 0;
        ClearSelectionButton.IsEnabled = !_running && _results.Any(r => r.IsSelected);
    }

    private static string CsvEscape(string? value)
    {
        value ??= "";
        if (value.Contains(',') || value.Contains('"') || value.Contains('\n') || value.Contains('\r'))
            return "\"" + value.Replace("\"", "\"\"") + "\"";
        return value;
    }

    private static string WriteSelectionCsv(IReadOnlyList<ResultRow> rows)
    {
        var columns = rows[0].AllFields.Keys.ToList();
        foreach (var required in new[] { "Host", "Port", "Status", "DownloadMbps" })
        {
            if (!columns.Contains(required))
                throw new InvalidOperationException("Selected row is missing required column: " + required);
        }
        var dir = Path.Combine(Path.GetTempPath(), "TestFreeSstpServers");
        Directory.CreateDirectory(dir);
        var path = Path.Combine(dir, $"selection_{DateTime.Now:yyyyMMdd_HHmmss}_{Guid.NewGuid():N}.csv");
        var sb = new StringBuilder();
        sb.AppendLine(string.Join(",", columns.Select(CsvEscape)));
        foreach (var row in rows)
        {
            sb.AppendLine(string.Join(",", columns.Select(c =>
                CsvEscape(row.AllFields.TryGetValue(c, out var v) ? v : ""))));
        }
        File.WriteAllText(path, sb.ToString(), new UTF8Encoding(false));
        return path;
    }

    private void ResultsGrid_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (ResultsGrid.SelectedItem is not ResultRow row) return;
        DetailBox.Text = $"Eligibility: {row.EligibilityReason}{Environment.NewLine}" +
                         string.Join(Environment.NewLine,
                             row.AllFields.Select(kv => $"{kv.Key}: {kv.Value}"));
    }

    // ---------- helpers ----------

    private void SetRunning(bool running)
    {
        _running = running;
        TestNewButton.IsEnabled = !running;
        VerifyButton.IsEnabled = !running;
        ReportOnlyButton.IsEnabled = !running;
        ListButton.IsEnabled = !running;
        CancelButton.IsEnabled = running;
        if (running) StatusText.Text = "Running...";
        else if (StatusText.Text == "Running...") StatusText.Text = "Ready";
        UpdateSelectionUi();
    }

    private void AppendLog(string line)
    {
        Dispatcher.Invoke(() =>
        {
            LogBox.AppendText(line + Environment.NewLine);
            LogBox.ScrollToEnd();
        });
    }

    private static void SelectCombo(ComboBox combo, string tag)
    {
        foreach (var item in combo.Items.OfType<ComboBoxItem>())
            if ((string?)item.Tag == tag) { combo.SelectedItem = item; return; }
        combo.SelectedIndex = 0;
    }

    private static string ComboTag(ComboBox combo) =>
        (combo.SelectedItem as ComboBoxItem)?.Tag as string ?? "";

    private static int ParseInt(string text, int fallback) =>
        int.TryParse(text.Trim(), out var v) ? v : fallback;

    /// <summary>Splits user-typed extra arguments, honoring double quotes.</summary>
    private static IEnumerable<string> SplitArguments(string text)
    {
        var current = new StringBuilder();
        var inQuotes = false;
        foreach (var c in text)
        {
            if (c == '"') inQuotes = !inQuotes;
            else if (char.IsWhiteSpace(c) && !inQuotes)
            {
                if (current.Length > 0) { yield return current.ToString(); current.Clear(); }
            }
            else current.Append(c);
        }
        if (current.Length > 0) yield return current.ToString();
    }
}
