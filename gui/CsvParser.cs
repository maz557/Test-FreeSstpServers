using System.Globalization;
using System.IO;
using System.Text;

namespace TestFreeSstpServers.Gui;

/// <summary>Minimal RFC-4180 CSV reader (quoted fields, embedded commas/newlines).</summary>
public static class CsvParser
{
    public static List<Dictionary<string, string>> Parse(string path)
    {
        var text = File.ReadAllText(path, Encoding.UTF8);
        if (text.Length > 0 && text[0] == '\uFEFF') text = text[1..];
        var rows = new List<List<string>>();
        var field = new StringBuilder();
        var row = new List<string>();
        var inQuotes = false;

        for (var i = 0; i < text.Length; i++)
        {
            var c = text[i];
            if (inQuotes)
            {
                if (c == '"')
                {
                    if (i + 1 < text.Length && text[i + 1] == '"') { field.Append('"'); i++; }
                    else inQuotes = false;
                }
                else field.Append(c);
            }
            else if (c == '"') inQuotes = true;
            else if (c == ',') { row.Add(field.ToString()); field.Clear(); }
            else if (c == '\r' || c == '\n')
            {
                if (c == '\r' && i + 1 < text.Length && text[i + 1] == '\n') i++;
                row.Add(field.ToString()); field.Clear();
                if (row.Count > 1 || row[0].Length > 0) rows.Add(row);
                row = new List<string>();
            }
            else field.Append(c);
        }
        if (field.Length > 0 || row.Count > 0) { row.Add(field.ToString()); rows.Add(row); }
        if (rows.Count == 0) return new List<Dictionary<string, string>>();

        var headers = rows[0];
        var result = new List<Dictionary<string, string>>();
        foreach (var r in rows.Skip(1))
        {
            var dict = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase);
            for (var i = 0; i < headers.Count; i++)
                dict[headers[i].Trim()] = i < r.Count ? r[i].Trim() : "";
            result.Add(dict);
        }
        return result;
    }

    public static string Get(IReadOnlyDictionary<string, string> row, params string[] names)
    {
        foreach (var n in names)
            if (row.TryGetValue(n, out var v) && v.Length > 0) return v;
        return "";
    }

    public static double? GetDouble(IReadOnlyDictionary<string, string> row, params string[] names)
    {
        var s = Get(row, names);
        return double.TryParse(s, NumberStyles.Any, CultureInfo.InvariantCulture, out var d)
            ? d : null;
    }

    public static ResultRow ToResultRow(Dictionary<string, string> r)
    {
        var flags = new List<string>();
        void Flag(string column, string label)
        {
            var v = Get(r, column);
            if (v.Equals("true", StringComparison.OrdinalIgnoreCase) || v == "1") flags.Add(label);
        }
        Flag("IpIsVpn", "VPN");
        Flag("IpIsProxy", "Proxy");
        Flag("IpIsTor", "Tor");
        Flag("IpIsHosting", "Hosting");

        var status = Get(r, "Status", "Verdict", "Result");
        var downloadMbps = GetDouble(r, "DownloadMbps");
        var isNewServerResult = r.ContainsKey("Server") && r.ContainsKey("Status") &&
                                r.ContainsKey("DownloadComplete") && r.ContainsKey("TcpReachable");
        var eligibilityReason = "";
        if (!isNewServerResult) eligibilityReason = "Not a new-server results row.";
        else if (!string.Equals(status, "WORKING_TUNNEL_AND_INTERNET", StringComparison.Ordinal))
            eligibilityReason = "Not confirmed for installation: " + (status.Length > 0 ? status : "no status");
        else if (!(downloadMbps > 0)) eligibilityReason = "No usable download measurement.";
        else eligibilityReason = "Confirmed with download measurement - eligible to install.";

        return new ResultRow
        {
            IsNewServerResult = isNewServerResult,
            IsInstallable = eligibilityReason.StartsWith("Confirmed", StringComparison.Ordinal),
            EligibilityReason = eligibilityReason,
            Host = Get(r, "Host", "ServerHost", "Hostname", "ProfileName", "Name"),
            Country = Get(r, "Country", "IpCountry"),
            Status = status,
            DownloadMbps = downloadMbps,
            VPNLatencyMs = GetDouble(r, "VPNLatencyMs", "MeasuredLatencyMs", "LatencyMs"),
            SelectionScore = GetDouble(r, "SelectionScore"),
            VPNPublicIP = Get(r, "ExitIp", "VPNPublicIP", "PublicIP"),
            PurityScore = GetDouble(r, "PurityScore"),
            PurityGrade = Get(r, "PurityGrade"),
            IpNetworkType = Get(r, "IpNetworkType", "NetworkType"),
            Flags = string.Join(", ", flags),
            Ipv6LeakStatus = Get(r, "Ipv6LeakStatus"),
            DnsLeakStatus = Get(r, "DnsLeakStatus"),
            AllFields = r,
        };
    }
}
