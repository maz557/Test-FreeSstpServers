# Pester tests for v16.9.0 helpers (quality, leaks, ranking, selection install).
#
# The main script is never dot-sourced and its entry point never runs here:
# only the pure helper functions are extracted from its AST and defined in
# this scope. Provider responses are inline JSON fixtures; no network call
# is made by these tests.

BeforeAll {
    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:ScriptPath = Join-Path $script:RepoRoot 'Test-FreeSstpServers.ps1'
    $script:ScriptText = Get-Content -LiteralPath $script:ScriptPath -Raw

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile(
        $script:ScriptPath, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors -and $parseErrors.Count -gt 0) {
        throw "Main script does not parse: $($parseErrors[0].Message)"
    }
    $script:ScriptAst = $ast

    $wanted = @(
        'Get-IpPurityGrade'
        'Get-BasicIpQualityScore'
        'New-IpQualityResult'
        'ConvertFrom-IpApiQualityResponse'
        'ConvertFrom-IpqsQualityResponse'
        'Get-IpQualityCacheKey'
        'Initialize-IpQualityFields'
        'Get-DnsLeakStatus'
        'Add-SelectionScores'
        'Test-SstpHostName'
        'Format-SstpServerAddress'
        'Read-SstpSelectionCsv'
    )
    $definitions = $ast.FindAll({
        param($node)
        $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $wanted -contains $node.Name
    }, $true)
    foreach ($definition in $definitions) {
        . ([scriptblock]::Create($definition.Extent.Text))
    }
    $script:DefinedFunctions = @($definitions | ForEach-Object { $_.Name })

    function Get-ScriptStringArray {
        param([Parameter(Mandatory)][string]$Name)
        $assignment = $script:ScriptAst.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
                $node.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and
                $node.Left.VariablePath.UserPath -eq $Name
        }, $true) | Select-Object -First 1
        if (-not $assignment) { return @() }
        return @($assignment.Right.FindAll({
            param($node)
            $node -is [System.Management.Automation.Language.StringConstantExpressionAst]
        }, $true) | ForEach-Object { $_.Value })
    }

    # Call a helper without hard-coding its parameter names: values are
    # supplied by matching parameter names against a candidate map, falling
    # back to positional binding for the first parameter.
    function Invoke-QualityHelper {
        param(
            [Parameter(Mandatory)][string]$Name,
            [Parameter(Mandatory)][hashtable]$Candidates,
            [object]$PositionalValue
        )
        $command = Get-Command $Name -ErrorAction Stop
        $arguments = @{}
        foreach ($parameterName in $command.Parameters.Keys) {
            foreach ($candidateName in $Candidates.Keys) {
                if ($parameterName -ieq $candidateName) {
                    $arguments[$parameterName] = $Candidates[$candidateName]
                }
            }
        }
        if ($arguments.Count -eq 0 -and $null -ne $PositionalValue) {
            return & $Name $PositionalValue
        }
        return & $Name @arguments
    }

    function Get-ResultField {
        param([object]$Result, [string[]]$Names)
        if ($null -eq $Result) { return $null }
        foreach ($name in $Names) {
            if ($Result -is [hashtable] -and $Result.ContainsKey($name)) {
                return $Result[$name]
            }
            $property = $Result.PSObject.Properties[$name]
            if ($property) { return $property.Value }
        }
        return $null
    }

    $script:IpApiCleanJson = @'
{
  "status": "success",
  "country": "Netherlands",
  "countryCode": "NL",
  "isp": "Example Residential ISP",
  "org": "Example Residential ISP",
  "as": "AS64500 Example Residential ISP",
  "mobile": false,
  "proxy": false,
  "hosting": false,
  "query": "203.0.113.7"
}
'@

    $script:IpApiFlaggedJson = @'
{
  "status": "success",
  "country": "Germany",
  "countryCode": "DE",
  "isp": "Example Hosting GmbH",
  "org": "Example Hosting GmbH",
  "as": "AS64501 Example Hosting GmbH",
  "mobile": false,
  "proxy": true,
  "hosting": true,
  "query": "198.51.100.9"
}
'@

    $script:IpqsCleanJson = @'
{
  "success": true,
  "message": "Success",
  "fraud_score": 12,
  "country_code": "NL",
  "region": "North Holland",
  "city": "Amsterdam",
  "ISP": "Example Residential ISP",
  "ASN": 64500,
  "organization": "Example Residential ISP",
  "is_crawler": false,
  "timezone": "Europe/Amsterdam",
  "mobile": false,
  "host": "203.0.113.7",
  "proxy": false,
  "vpn": false,
  "tor": false,
  "active_vpn": false,
  "active_tor": false,
  "recent_abuse": false,
  "bot_status": false,
  "connection_type": "Residential",
  "abuse_velocity": "none"
}
'@

    $script:IpqsFlaggedJson = @'
{
  "success": true,
  "message": "Success",
  "fraud_score": 88,
  "country_code": "DE",
  "region": "Hesse",
  "city": "Frankfurt",
  "ISP": "Example Hosting GmbH",
  "ASN": 64501,
  "organization": "Example Hosting GmbH",
  "is_crawler": false,
  "timezone": "Europe/Berlin",
  "mobile": false,
  "host": "198.51.100.9",
  "proxy": true,
  "vpn": true,
  "tor": false,
  "active_vpn": true,
  "active_tor": false,
  "recent_abuse": true,
  "bot_status": false,
  "connection_type": "Data Center",
  "abuse_velocity": "high"
}
'@
}

Describe 'IP quality helper extraction' {
    It 'defines every pure helper from the main script AST' {
        foreach ($name in @(
            'Get-IpPurityGrade', 'Get-BasicIpQualityScore', 'New-IpQualityResult',
            'ConvertFrom-IpApiQualityResponse', 'ConvertFrom-IpqsQualityResponse',
            'Get-IpQualityCacheKey', 'Initialize-IpQualityFields', 'Get-DnsLeakStatus',
            'Add-SelectionScores')) {
            $script:DefinedFunctions | Should -Contain $name
        }
    }

    It 'defines exactly 50 script parameters' {
        $script:ScriptAst.ParamBlock.Parameters.Count | Should -Be 50
    }

    It 'exposes the opt-in command-line parameters' {
        foreach ($name in @(
            'IpQualityCheck', 'IpQualityProvider', 'IpQualityTopN',
            'MinPurityScore', 'LeakCheck', 'IpQualityCacheHours',
            'PromptIpQuality', 'InstallSelectionCsv')) {
            $script:ScriptText | Should -Match "\`$$name\b"
        }
    }

    It 'extends RankMode with Clean and BalancedClean' {
        $script:ScriptText | Should -Match "'Clean'"
        $script:ScriptText | Should -Match "'BalancedClean'"
    }

    It 'appends the IP quality and leak CSV columns' {
        foreach ($column in @(
            'ExitIp', 'IpQualityStatus', 'PurityScore', 'PurityGrade',
            'IpCountry', 'IpAsn', 'IpOrg', 'IpNetworkType', 'IpIsProxy',
            'IpIsVpn', 'IpIsTor', 'IpIsHosting', 'IpFraudScore',
            'IpQualityProvider', 'IpQualityEvidence', 'IpQualityCheckedAt',
            'Ipv6LeakStatus', 'DnsLeakStatus')) {
            $script:ScriptText | Should -Match $column
        }
    }
}

Describe 'CSV schema projection' {
    It 'projects the 43 v16.5.1 columns followed by the 18 v16.8.0 columns' {
        $old = @(
            'Country', 'Source', 'Server', 'Host', 'Port', 'PingMs', 'VPNServerAddress',
            'WindowsStoredServerAddress', 'ProfilePortVerified', 'TcpReachable',
            'TcpConnectMs', 'TcpProbeError', 'VPNLatencyMs', 'VPNLatencyMethod',
            'VPNLatencySamples', 'VPNLatencyMin', 'VPNLatencyMax', 'VPNLatencyError',
            'VPNConnected', 'VPNConnectSeconds', 'BaselineIPv4', 'VPNIPv4', 'IPv4Changed',
            'BaselineIPv6', 'VPNIPv6', 'IPv6Changed', 'RouteVerificationFamily',
            'VPNPublicIP', 'PublicIPChanged', 'DownloadMbps', 'DownloadMB',
            'DownloadSeconds', 'DownloadComplete', 'DownloadSamples', 'DownloadMinMbps',
            'DownloadMaxMbps', 'DownloadError', 'Status', 'Error', 'MeasuredLatencyMs',
            'SpeedScore', 'LatencyScore', 'SelectionScore'
        )
        $new = @(
            'ExitIp', 'IpQualityStatus', 'PurityScore', 'PurityGrade', 'IpCountry',
            'IpAsn', 'IpOrg', 'IpNetworkType', 'IpIsProxy', 'IpIsVpn', 'IpIsTor',
            'IpIsHosting', 'IpFraudScore', 'IpQualityProvider', 'IpQualityEvidence',
            'IpQualityCheckedAt', 'Ipv6LeakStatus', 'DnsLeakStatus'
        )
        $columns = @(Get-ScriptStringArray -Name 'resultCsvColumns')
        $columns.Count | Should -Be 61
        ($columns -join ',') | Should -Be ((@($old) + @($new)) -join ',')
    }

    It 'projects the 45 v16.5.1 existing-profile columns followed by the 18 new columns' {
        $old = @(
            'ProfileName', 'Scope', 'ServerAddress', 'Host', 'Port', 'WasConnectedAtStart',
            'TcpReachable', 'TcpConnectMs', 'TcpProbeError', 'TcpAttempts',
            'CredentialSource', 'DialAttempts', 'VPNConnected', 'VPNConnectSeconds',
            'BaselineIPv4', 'VPNIPv4', 'IPv4Changed', 'BaselineIPv6', 'VPNIPv6',
            'IPv6Changed', 'RouteVerificationFamily', 'VPNPublicIP', 'PublicIPChanged',
            'VPNLatencyMs', 'VPNLatencyMethod', 'VPNLatencySamples', 'VPNLatencyMin',
            'VPNLatencyMax', 'VPNLatencyError', 'DownloadMbps', 'DownloadMB',
            'DownloadSeconds', 'DownloadComplete', 'DownloadSamples', 'DownloadMinMbps',
            'DownloadMaxMbps', 'DownloadError', 'InternetReachable', 'InternetCheckUrl',
            'Status', 'Verdict', 'PlannedAction', 'ActionTaken',
            'PostTestDisconnectFailed', 'Error'
        )
        $new = @(
            'ExitIp', 'IpQualityStatus', 'PurityScore', 'PurityGrade', 'IpCountry',
            'IpAsn', 'IpOrg', 'IpNetworkType', 'IpIsProxy', 'IpIsVpn', 'IpIsTor',
            'IpIsHosting', 'IpFraudScore', 'IpQualityProvider', 'IpQualityEvidence',
            'IpQualityCheckedAt', 'Ipv6LeakStatus', 'DnsLeakStatus'
        )
        $columns = @(Get-ScriptStringArray -Name 'existingResultCsvColumns')
        $columns.Count | Should -Be 63
        ($columns -join ',') | Should -Be ((@($old) + @($new)) -join ',')
    }
}

Describe 'Get-IpPurityGrade' {
    It 'grades <Score> as <Grade>' -TestCases @(
        @{ Score = 100; Grade = 'A+' }
        @{ Score = 91;  Grade = 'A+' }
        @{ Score = 90;  Grade = 'A' }
        @{ Score = 81;  Grade = 'A' }
        @{ Score = 80;  Grade = 'B' }
        @{ Score = 66;  Grade = 'B' }
        @{ Score = 65;  Grade = 'C' }
        @{ Score = 46;  Grade = 'C' }
        @{ Score = 45;  Grade = 'D' }
        @{ Score = 21;  Grade = 'D' }
        @{ Score = 20;  Grade = 'F' }
        @{ Score = 0;   Grade = 'F' }
    ) {
        param($Score, $Grade)
        $result = Invoke-QualityHelper -Name 'Get-IpPurityGrade' -PositionalValue $Score -Candidates @{
            Score = $Score; PurityScore = $Score; Value = $Score
        }
        [string]$result | Should -Be $Grade
    }
}

Describe 'Get-BasicIpQualityScore' {
    It 'gives a clean residential exit a high score' {
        $response = $script:IpApiCleanJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'Get-BasicIpQualityScore' -PositionalValue $response -Candidates @{
            Response = $response; IpApiResponse = $response; Data = $response
            IsProxy = $false; Proxy = $false
            IsHosting = $false; Hosting = $false
            IsMobile = $false; Mobile = $false
            CountryMismatch = $false; ExpectedCountry = 'Netherlands'
            Country = 'Netherlands'
        }
        $score = if ($result -is [ValueType]) { [double]$result }
                 else { [double](Get-ResultField $result @('PurityScore', 'Score')) }
        $score | Should -BeGreaterOrEqual 90
    }

    It 'penalizes proxy and hosting flags' {
        $response = $script:IpApiFlaggedJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'Get-BasicIpQualityScore' -PositionalValue $response -Candidates @{
            Response = $response; IpApiResponse = $response; Data = $response
            IsProxy = $true; Proxy = $true
            IsHosting = $true; Hosting = $true
            IsMobile = $false; Mobile = $false
            CountryMismatch = $false; ExpectedCountry = 'Germany'
            Country = 'Germany'
        }
        $score = if ($result -is [ValueType]) { [double]$result }
                 else { [double](Get-ResultField $result @('PurityScore', 'Score')) }
        # Plan deductions: proxy -35, hosting -20 from 100.
        $score | Should -BeLessOrEqual 45
        $score | Should -BeGreaterOrEqual 0
    }
}

Describe 'ConvertFrom-IpApiQualityResponse' {
    It 'maps a clean ip-api response' {
        $response = $script:IpApiCleanJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'ConvertFrom-IpApiQualityResponse' -PositionalValue $response -Candidates @{
            Response = $response; Json = $script:IpApiCleanJson
            Content = $script:IpApiCleanJson; Data = $response
            ExitIp = '203.0.113.7'; IpAddress = '203.0.113.7'
            ExpectedCountry = 'Netherlands'
        }
        [string](Get-ResultField $result @('IpCountry', 'Country')) |
            Should -Match 'Netherlands|NL'
        [bool](Get-ResultField $result @('IpIsProxy', 'IsProxy', 'Proxy')) |
            Should -BeFalse
        [bool](Get-ResultField $result @('IpIsHosting', 'IsHosting', 'Hosting')) |
            Should -BeFalse
    }

    It 'maps proxy and hosting flags from a flagged response' {
        $response = $script:IpApiFlaggedJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'ConvertFrom-IpApiQualityResponse' -PositionalValue $response -Candidates @{
            Response = $response; Json = $script:IpApiFlaggedJson
            Content = $script:IpApiFlaggedJson; Data = $response
            ExitIp = '198.51.100.9'; IpAddress = '198.51.100.9'
            ExpectedCountry = 'Germany'
        }
        [bool](Get-ResultField $result @('IpIsProxy', 'IsProxy', 'Proxy')) |
            Should -BeTrue
        [bool](Get-ResultField $result @('IpIsHosting', 'IsHosting', 'Hosting')) |
            Should -BeTrue
        $score = Get-ResultField $result @('PurityScore', 'Score')
        if ($null -ne $score) { [double]$score | Should -BeLessOrEqual 45 }
    }

    It 'returns INCONCLUSIVE with no purity score for an incomplete ip-api response' {
        $response = [pscustomobject]@{ status = 'success'; country = 'NL'; proxy = $false }
        $result = ConvertFrom-IpApiQualityResponse -Response $response -ExpectedCountry 'NL'
        [string]$result.IpQualityStatus | Should -Be 'INCONCLUSIVE'
        $result.PurityScore | Should -BeNullOrEmpty
        [string]$result.PurityGrade | Should -Be ''
        [string]$result.IpQualityEvidence | Should -Match 'Incomplete'
    }
}

Describe 'ConvertFrom-IpqsQualityResponse' {
    It 'derives purity from the fraud score of a clean response' {
        $response = $script:IpqsCleanJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'ConvertFrom-IpqsQualityResponse' -PositionalValue $response -Candidates @{
            Response = $response; Json = $script:IpqsCleanJson
            Content = $script:IpqsCleanJson; Data = $response
            ExitIp = '203.0.113.7'; IpAddress = '203.0.113.7'
        }
        [double](Get-ResultField $result @('IpFraudScore', 'FraudScore')) |
            Should -Be 12
        $score = Get-ResultField $result @('PurityScore', 'Score')
        if ($null -ne $score) { [double]$score | Should -Be 88 }
        [bool](Get-ResultField $result @('IpIsVpn', 'IsVpn', 'Vpn')) |
            Should -BeFalse
        [bool](Get-ResultField $result @('IpIsHosting', 'IsHosting', 'Hosting')) |
            Should -BeFalse
    }

    It 'returns INCONCLUSIVE with no purity score when IPQS reports failure' {
        $response = [pscustomobject]@{ success = $false; message = 'Invalid API key' }
        $result = ConvertFrom-IpqsQualityResponse -Response $response
        [string]$result.IpQualityStatus | Should -Be 'INCONCLUSIVE'
        $result.PurityScore | Should -BeNullOrEmpty
        [string]$result.IpQualityGrade | Should -Be ''
        [string]$result.IpQualityEvidence | Should -Match 'Invalid API key'
    }

    It 'maps VPN, proxy and abuse flags from a flagged response' {
        $response = $script:IpqsFlaggedJson | ConvertFrom-Json
        $result = Invoke-QualityHelper -Name 'ConvertFrom-IpqsQualityResponse' -PositionalValue $response -Candidates @{
            Response = $response; Json = $script:IpqsFlaggedJson
            Content = $script:IpqsFlaggedJson; Data = $response
            ExitIp = '198.51.100.9'; IpAddress = '198.51.100.9'
        }
        [double](Get-ResultField $result @('IpFraudScore', 'FraudScore')) |
            Should -Be 88
        [bool](Get-ResultField $result @('IpIsVpn', 'IsVpn', 'Vpn')) |
            Should -BeTrue
        [bool](Get-ResultField $result @('IpIsProxy', 'IsProxy', 'Proxy')) |
            Should -BeTrue
        [bool](Get-ResultField $result @('IpIsHosting', 'IsHosting', 'Hosting')) |
            Should -BeTrue
        $score = Get-ResultField $result @('PurityScore', 'Score')
        if ($null -ne $score) { [double]$score | Should -Be 12 }
    }
}

Describe 'Initialize-IpQualityFields' {
    It 'derives a plain exit IP from existing-profile fields with IPv4=x prefixes' {
        $record = [pscustomobject][ordered]@{
            VPNIPv4 = '203.0.113.7'
            VPNIPv6 = ''
            VPNPublicIP = 'IPv4=203.0.113.7'
            ExitIp = ''
        }
        $result = Initialize-IpQualityFields -Record $record
        [string]$result.ExitIp | Should -Be '203.0.113.7'
        [string]$result.IpQualityStatus | Should -Be 'NOT_CHECKED'
        [string]$result.Ipv6LeakStatus | Should -Be 'NOT_CHECKED'
    }

    It 'falls back to a bare VPNPublicIP and keeps an existing ExitIp' {
        $plain = [pscustomobject]@{ VPNPublicIP = '198.51.100.9'; ExitIp = '' }
        Initialize-IpQualityFields -Record $plain | Out-Null
        [string]$plain.ExitIp | Should -Be '198.51.100.9'

        $existing = [pscustomobject]@{ VPNPublicIP = '198.51.100.9'; ExitIp = '203.0.113.5' }
        Initialize-IpQualityFields -Record $existing | Out-Null
        [string]$existing.ExitIp | Should -Be '203.0.113.5'
    }

    It 'prefers a changed IPv6 exit over an unchanged baseline IPv4 address' {
        $record = [pscustomobject][ordered]@{
            VPNIPv4 = '192.0.2.10'
            VPNIPv6 = '2001:db8::20'
            IPv4Changed = 'No'
            IPv6Changed = 'Yes'
            PublicIPChanged = 'Yes'
            VPNPublicIP = 'IPv6=2001:db8::20'
            ExitIp = ''
        }
        Initialize-IpQualityFields -Record $record | Out-Null
        [string]$record.ExitIp | Should -Be '2001:db8::20'
    }

    It 'leaves ExitIp empty when no address family changed, so baseline IP is never sent' {
        $record = [pscustomobject][ordered]@{
            VPNIPv4 = '192.0.2.10'
            VPNIPv6 = ''
            IPv4Changed = 'No'
            IPv6Changed = 'Unknown'
            PublicIPChanged = 'No'
            VPNPublicIP = 'IPv4=192.0.2.10'
            ExitIp = ''
        }
        Initialize-IpQualityFields -Record $record | Out-Null
        [string]$record.ExitIp | Should -Be ''
    }
}

Describe 'Add-SelectionScores' {
    It 'uses purity only in Clean mode' {
        $records = @(
            [pscustomobject]@{ DownloadMbps = 10.0; VPNLatencyMs = 20.0; TcpConnectMs = 12.0; PurityScore = 80.0 }
            [pscustomobject]@{ DownloadMbps = 40.0; VPNLatencyMs = 40.0; TcpConnectMs = 15.0; PurityScore = 40.0 }
        )
        Add-SelectionScores -Records $records -RankMode Clean | Out-Null
        $records[0].SelectionScore | Should -Be 80
        $records[1].SelectionScore | Should -Be 40
    }

    It 'computes BalancedClean as 50% speed, 20% latency, 30% purity' {
        $records = @(
            [pscustomobject]@{ DownloadMbps = 100.0; VPNLatencyMs = 10.0; TcpConnectMs = 10.0; PurityScore = 100.0 }
            [pscustomobject]@{ DownloadMbps = 50.0; VPNLatencyMs = 30.0; TcpConnectMs = 10.0; PurityScore = 50.0 }
        )
        Add-SelectionScores -Records $records -RankMode BalancedClean | Out-Null
        $records[0].SelectionScore | Should -Be 100
        $records[1].SelectionScore | Should -Be 40
    }

    It 'keeps the original Balanced formula at 70% speed and 30% latency' {
        $records = @(
            [pscustomobject]@{ DownloadMbps = 100.0; VPNLatencyMs = 10.0; TcpConnectMs = 10.0; PurityScore = 10.0 }
            [pscustomobject]@{ DownloadMbps = 50.0; VPNLatencyMs = 30.0; TcpConnectMs = 10.0; PurityScore = 90.0 }
        )
        Add-SelectionScores -Records $records -RankMode Balanced | Out-Null
        $records[0].SelectionScore | Should -Be 100
        $records[1].SelectionScore | Should -Be 35
    }
}

Describe 'Get-DnsLeakStatus' {
    It 'returns UNKNOWN when either side is missing' {
        Get-DnsLeakStatus -BaselineDnsServers @() -TunnelDnsServers @('1.1.1.1') |
            Should -Be 'UNKNOWN'
        Get-DnsLeakStatus -BaselineDnsServers @('1.1.1.1') -TunnelDnsServers @() |
            Should -Be 'UNKNOWN'
    }

    It 'flags a baseline resolver still visible during the tunnel' {
        Get-DnsLeakStatus -BaselineDnsServers @('192.168.1.1') -TunnelDnsServers @('10.0.0.1', '192.168.1.1') |
            Should -Be 'DNS_LEAK_SUSPECTED'
    }

    It 'reports NO_BASELINE_RESOLVER_SEEN when only new resolvers are present' {
        Get-DnsLeakStatus -BaselineDnsServers @('192.168.1.1') -TunnelDnsServers @('10.0.0.1') |
            Should -Be 'NO_BASELINE_RESOLVER_SEEN'
    }
}

Describe 'Get-IpQualityCacheKey' {
    It 'is deterministic for the same exit IP and provider' {
        $candidates = @{
            ExitIp = '203.0.113.7'; IpAddress = '203.0.113.7'; Ip = '203.0.113.7'
            Provider = 'Basic'; IpQualityProvider = 'Basic'
        }
        $first = Invoke-QualityHelper -Name 'Get-IpQualityCacheKey' `
            -PositionalValue '203.0.113.7' -Candidates $candidates
        $second = Invoke-QualityHelper -Name 'Get-IpQualityCacheKey' `
            -PositionalValue '203.0.113.7' -Candidates $candidates
        [string]$first | Should -Not -BeNullOrEmpty
        [string]$second | Should -Be ([string]$first)
    }

    It 'differs for a different exit IP' {
        $first = Invoke-QualityHelper -Name 'Get-IpQualityCacheKey' `
            -PositionalValue '203.0.113.7' -Candidates @{
                ExitIp = '203.0.113.7'; IpAddress = '203.0.113.7'; Ip = '203.0.113.7'
                Provider = 'Basic'; IpQualityProvider = 'Basic'
            }
        $other = Invoke-QualityHelper -Name 'Get-IpQualityCacheKey' `
            -PositionalValue '198.51.100.9' -Candidates @{
                ExitIp = '198.51.100.9'; IpAddress = '198.51.100.9'; Ip = '198.51.100.9'
                Provider = 'Basic'; IpQualityProvider = 'Basic'
            }
        [string]$other | Should -Not -Be ([string]$first)
    }
}

Describe 'Non-interactive hidden GUI runs' {
    It 'defines the flag in the script and sets it for hidden GUI actions' {
        $script:ScriptText | Should -Match 'SSTP_NON_INTERACTIVE'
        $guiText = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'gui\MainWindow.xaml.cs') -Raw
        $guiText | Should -Match 'SSTP_NON_INTERACTIVE'
        $guiText | Should -Match 'action != GuiAction\.VerifyExisting'
    }

    It 'guards hidden-run prompt sites with the non-interactive flag' {
        $promptGuards = [regex]::Matches($script:ScriptText, [regex]::Escape('if ($script:NonInteractiveMode) {')).Count
        $promptGuards | Should -BeGreaterOrEqual 10
        $script:ScriptText | Should -Match 'Interactive source selection is unavailable in the GUI'
        $script:ScriptText | Should -Match 'Deletion confirmations are never'
    }
}
Describe 'Read-SstpSelectionCsv' {
    BeforeEach {
        $script:SelectionTestDir = Join-Path ([System.IO.Path]::GetTempPath()) ("sstp-selection-test-" + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:SelectionTestDir -Force | Out-Null
    }
    AfterEach {
        if (Test-Path -LiteralPath $script:SelectionTestDir) {
            Remove-Item -LiteralPath $script:SelectionTestDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    It 'normalizes a confirmed row with a download measurement' {
        $path = Join-Path $script:SelectionTestDir 'selection.csv'
        @'
Host,Port,Country,Status,DownloadMbps,VPNLatencyMs,SelectionScore,PurityScore
ams-01.example.net,8443,NL,WORKING_TUNNEL_AND_INTERNET,48.6,32,78.4,80
'@ | Set-Content -LiteralPath $path -Encoding utf8
        $rows = @(Read-SstpSelectionCsv -Path $path)
        $rows.Count | Should -Be 1
        $rows[0].Host | Should -Be 'ams-01.example.net'
        $rows[0].Port | Should -Be 8443
        $rows[0].Server | Should -Be 'ams-01.example.net:8443'
        [double]$rows[0].DownloadMbps | Should -Be 48.6
        [double]$rows[0].PurityScore | Should -Be 80
    }

    It 'rejects a row that is not confirmed' {
        $path = Join-Path $script:SelectionTestDir 'failed.csv'
        @'
Host,Port,Country,Status,DownloadMbps,PurityScore
bad.example.net,443,DE,CONNECTED_NO_DOWNLOAD,,80
'@ | Set-Content -LiteralPath $path -Encoding utf8
        { Read-SstpSelectionCsv -Path $path } | Should -Throw '*not installable*'
    }

    It 'rejects a confirmed row without a usable download value' {
        $path = Join-Path $script:SelectionTestDir 'nodownload.csv'
        @'
Host,Port,Country,Status,DownloadMbps,PurityScore
bad.example.net,443,DE,WORKING_TUNNEL_AND_INTERNET,0,80
'@ | Set-Content -LiteralPath $path -Encoding utf8
        { Read-SstpSelectionCsv -Path $path } | Should -Throw '*no usable download*'
    }

    It 'enforces MinPurityScore and deduplicates host:port rows' {
        $path = Join-Path $script:SelectionTestDir 'dupes.csv'
        @'
Host,Port,Country,Status,DownloadMbps,PurityScore
ams-01.example.net,443,NL,WORKING_TUNNEL_AND_INTERNET,48.6,80
AMS-01.EXAMPLE.NET,443,NL,WORKING_TUNNEL_AND_INTERNET,47.0,79
low.example.net,443,DE,WORKING_TUNNEL_AND_INTERNET,20.0,45
'@ | Set-Content -LiteralPath $path -Encoding utf8
        $rows = @(Read-SstpSelectionCsv -Path $path)
        $rows.Count | Should -Be 2
        { Read-SstpSelectionCsv -Path $path -MinPurityScore 50 } | Should -Throw '*MinPurityScore*'
    }
}
