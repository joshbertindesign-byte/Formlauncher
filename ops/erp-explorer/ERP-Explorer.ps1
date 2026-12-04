# ERP explorer (Dec 2026): a read-only way to look around the ERP's SQL Server database, so we can learn what the tables and
# columns mean and find where rack status lives. It is a plain PowerShell script (no compiled program, nothing to install).
#
# READ-ONLY BY DESIGN
#   - It asks for a SELECT-only login (the real protection). It tells you on "Test" if that login could write.
#   - It only ever runs one SELECT at a time: anything else (INSERT, UPDATE, DELETE, EXEC, SELECT INTO ...) is refused before it is sent.
#   - Rows are capped (default 50) and every query times out after 30 seconds.
# CREDENTIALS
#   - The server name, database and login are typed here once (option 1) and saved in %LOCALAPPDATA%\FpErp\connection.xml for THIS
#     Windows user on THIS PC only; the password is encrypted by Windows and cannot be read on another PC or by another user.
#   - Nothing is saved in this folder, the repository or the share. Never paste the password into a chat or file.
# OUTPUT
#   - Every result is also written to %LOCALAPPDATA%\FpErp\out\ (text, and CSV if asked). The results can contain plant data: keep
#     them out of the repository.
# Run:  powershell -NoProfile -ExecutionPolicy Bypass -File .\ERP-Explorer.ps1        (a numbered menu)
# Or one step at a time: -Setup | -Test | -Tables | -Find word | -Columns table | -Peek table | -Query "SELECT ..."  [-Rows 100] [-Csv]
param([switch]$Setup, [switch]$Test, [switch]$Databases, [switch]$Tables, [string]$Find = '', [string]$Columns = '', [string]$Peek = '', [string]$Query = '', [int]$Rows = 50, [switch]$Csv)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Dir = Join-Path $env:LOCALAPPDATA 'FpErp'
$ConnFile = Join-Path $Dir 'connection.xml'
$OutDir = Join-Path $Dir 'out'
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---------- connection ----------
function Save-Connection {
  Write-Host 'Connection set-up. Nothing typed here is shown on the screen again or saved in the repository.' -ForegroundColor Cyan
  $server = (Read-Host 'SQL Server name (for example SERVER or SERVER\INSTANCE)').Trim()
  $db = (Read-Host 'Database name (press Enter if you do not know it: option 8 then lists what this login can see)').Trim()
  $mode = Read-Host 'Sign in with 1 = a SQL login and password, 2 = this Windows account  [1]'
  $c = [ordered]@{ Server = $server; Database = $db; Windows = ($mode -eq '2'); User = ''; Password = $null; TrustCert = $false }
  if (-not $c.Windows) { $c.User = (Read-Host 'Login name').Trim(); $c.Password = Read-Host 'Password' -AsSecureString }
  $t = Read-Host 'Trust the server certificate? Say y only if a connection fails with a certificate error  [n]'
  $c.TrustCert = ($t -match '^(y|yes)$')
  [PSCustomObject]$c | Export-Clixml -LiteralPath $ConnFile
  Write-Host "Saved for this Windows user on this PC only: $ConnFile" -ForegroundColor Green
}
function Open-Connection {
  if (-not (Test-Path -LiteralPath $ConnFile)) { throw 'No connection saved yet. Choose the set-up option first.' }
  $c = Import-Clixml -LiteralPath $ConnFile
  $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
  $b['Data Source'] = $c.Server; $b['Connect Timeout'] = 10; $b['Application Name'] = 'FP-ERP-Explorer'
  if ($c.Database) { $b['Initial Catalog'] = $c.Database }
  if ($c.TrustCert) { $b['TrustServerCertificate'] = $true }
  if ($c.Windows) { $b['Integrated Security'] = $true }
  else {
    $b['User ID'] = $c.User
    $b['Password'] = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($c.Password))
  }
  $cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString)
  $cn.Open()
  $cn
}

# ---------- running a query (one read-only statement, capped rows) ----------
$Banned = '\b(insert|update|delete|merge|drop|alter|create|truncate|exec|execute|grant|revoke|deny|into|backup|restore|bulk|waitfor|shutdown|kill|use|dbcc|openrowset|opendatasource|openquery)\b|\bxp_|\bsp_'
function Test-ReadOnlySql($q) {
  $s = ($q -replace '(?s)/\*.*?\*/', ' ' -replace '--[^\r\n]*', ' ').Trim().TrimEnd(';').Trim()
  if ($s -notmatch '^(?i)(select|with)\b') { return 'Only a SELECT is allowed.' }
  if ($s.Contains(';')) { return 'Only one statement at a time (no semicolons).' }
  if ($s -match "(?i)$Banned") { return "That statement uses a word that is not allowed here ($($Matches[0]))." }
  $null
}
function Invoke-Sql($sql, $parameters, $max) {
  $cn = Open-Connection
  try {
    $cmd = $cn.CreateCommand(); $cmd.CommandText = $sql; $cmd.CommandTimeout = 30
    if ($parameters) { foreach ($k in $parameters.Keys) { [void]$cmd.Parameters.AddWithValue($k, $parameters[$k]) } }
    $da = New-Object System.Data.SqlClient.SqlDataAdapter($cmd)
    $ds = New-Object System.Data.DataSet
    [void]$da.Fill($ds, 0, $max, 'result')
    ,$ds.Tables['result']
  } finally { $cn.Close() }
}
function Show-Result($title, $table, [switch]$AsCsv) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
  $slug = (($title -replace '[^A-Za-z0-9]+', '-').Trim('-'))
  if ($slug.Length -gt 40) { $slug = $slug.Substring(0, 40) }
  $txt = Join-Path $OutDir "$stamp-$slug.txt"
  $cols = @(); if ($table) { $cols = @($table.Columns | ForEach-Object { $_.ColumnName }) }
  $rows = @()
  if ($table) {
    foreach ($r in $table.Rows) {
      $o = [ordered]@{}
      foreach ($c in $cols) { $v = $r[$c]; $o[$c] = if ($v -is [DBNull]) { '' } else { $v } }
      $rows += [PSCustomObject]$o
    }
  }
  $count = $rows.Count
  $body = if ($count) { ($rows | Format-Table -AutoSize -Wrap | Out-String -Width 220).TrimEnd() } else { '(no rows)' }
  $text = "$title`r`n$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  -  $count row(s) (capped)`r`n`r`n$body`r`n"
  [IO.File]::WriteAllText($txt, $text, [Text.UTF8Encoding]::new($false))
  Write-Host $text
  Write-Host "Saved: $txt" -ForegroundColor DarkGray
  if ($AsCsv -and $count) { $csv = [IO.Path]::ChangeExtension($txt, '.csv'); $rows | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8; Write-Host "Saved: $csv" -ForegroundColor DarkGray }
}
function Cols-Of($t) { @($t.Columns | ForEach-Object { $_.ColumnName }) }

# ---------- the steps ----------
function Do-Test {
  $t = Invoke-Sql "SELECT @@SERVERNAME AS server, DB_NAME() AS [database], SUSER_SNAME() AS login_name, LEFT(@@VERSION, 60) AS version" $null 1
  $p = Invoke-Sql "SELECT IS_ROLEMEMBER('db_datareader') AS can_read_all, IS_ROLEMEMBER('db_datawriter') AS db_datawriter, IS_ROLEMEMBER('db_owner') AS db_owner, IS_SRVROLEMEMBER('sysadmin') AS sysadmin" $null 1
  Show-Result 'Connection test' $t
  $r = $p.Rows[0]
  $writes = @(); if ($r.db_datawriter -eq 1) { $writes += 'db_datawriter' }; if ($r.db_owner -eq 1) { $writes += 'db_owner' }; if ($r.sysadmin -eq 1) { $writes += 'sysadmin' }
  if ($writes.Count) { Write-Host ("WARNING: this login is NOT read-only (it is in: {0}). Ask for a SELECT-only login before using it on live data." -f ($writes -join ', ')) -ForegroundColor Red }
  else { Write-Host 'Good: this login is in no role that can write (db_datawriter, db_owner, sysadmin). Individual table permissions are not checked here.' -ForegroundColor Green }
}
function Do-Databases {
  Show-Result 'Databases this login can see' (Invoke-Sql "SELECT name, state_desc, create_date FROM sys.databases ORDER BY name" $null 200) -AsCsv:$Csv
}
function Do-Tables {
  $q = "SELECT s.name AS [schema], t.name AS [table], SUM(p.rows) AS row_count FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1) GROUP BY s.name, t.name ORDER BY SUM(p.rows) DESC"
  Show-Result 'Tables with row counts' (Invoke-Sql $q $null 2000) -AsCsv:$Csv
}
function Do-Find($word) {
  $q = "SELECT TABLE_SCHEMA AS [schema], TABLE_NAME AS [table], COLUMN_NAME AS [column], DATA_TYPE AS type FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME LIKE @w OR COLUMN_NAME LIKE @w ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION"
  Show-Result "Tables and columns matching '$word'" (Invoke-Sql $q @{ '@w' = "%$word%" } 1000) -AsCsv:$Csv
}
function Split-Table($name) {
  if ($name -notmatch '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)?$') { throw 'A table name is letters, digits and underscores, optionally schema.table.' }
  $parts = $name.Split('.'); if ($parts.Count -eq 2) { @($parts[0], $parts[1]) } else { @('', $parts[0]) }
}
function Do-Columns($name) {
  $sch, $tbl = Split-Table $name
  $q = "SELECT COLUMN_NAME AS [column], DATA_TYPE AS type, CHARACTER_MAXIMUM_LENGTH AS length, IS_NULLABLE AS nullable FROM INFORMATION_SCHEMA.COLUMNS WHERE TABLE_NAME = @t AND (@s = '' OR TABLE_SCHEMA = @s) ORDER BY ORDINAL_POSITION"
  Show-Result "Columns of $name" (Invoke-Sql $q @{ '@t' = $tbl; '@s' = $sch } 500) -AsCsv:$Csv
}
function Do-Peek($name, $n) {
  $sch, $tbl = Split-Table $name
  $from = if ($sch) { "[$sch].[$tbl]" } else { "[$tbl]" }
  $n = [Math]::Max(1, [Math]::Min($n, 500))
  Show-Result "First $n rows of $name" (Invoke-Sql "SELECT TOP ($n) * FROM $from" $null $n) -AsCsv:$Csv
}
function Do-Query($q, $n) {
  $bad = Test-ReadOnlySql $q
  if ($bad) { throw $bad }
  Show-Result "Query: $($q.Trim())" (Invoke-Sql $q $null $n) -AsCsv:$Csv
}

# ---------- run ----------
function Guard($sb) { try { & $sb } catch { Write-Host ("Could not do that: " + $_.Exception.Message) -ForegroundColor Red } }

$any = $Setup -or $Test -or $Databases -or $Tables -or $Find -or $Columns -or $Peek -or $Query
if ($any) {
  Guard {
    if ($Setup) { Save-Connection }
    if ($Test) { Do-Test }
    if ($Databases) { Do-Databases }
    if ($Tables) { Do-Tables }
    if ($Find) { Do-Find $Find }
    if ($Columns) { Do-Columns $Columns }
    if ($Peek) { Do-Peek $Peek $Rows }
    if ($Query) { Do-Query $Query $Rows }
  }
  exit 0
}

while ($true) {
  Write-Host ''
  Write-Host 'ERP explorer (read-only)' -ForegroundColor Cyan
  Write-Host '  1  Set up the connection (once)'
  Write-Host '  2  Test it (and check the login cannot write)'
  Write-Host '  3  List the tables, biggest first'
  Write-Host '  4  Find a word in table and column names (try: rack)'
  Write-Host '  5  Show the columns of one table'
  Write-Host '  6  Peek at the first rows of one table'
  Write-Host '  7  Run my own SELECT'
  Write-Host '  8  List the databases this login can see (if you do not know the database name)'
  Write-Host '  0  Quit'
  $c = Read-Host 'Choose'
  Guard {
    switch ($c) {
      '1' { Save-Connection }
      '2' { Do-Test }
      '3' { Do-Tables }
      '4' { Do-Find (Read-Host 'Word to look for') }
      '5' { Do-Columns (Read-Host 'Table (name or schema.name)') }
      '6' { Do-Peek (Read-Host 'Table (name or schema.name)') $Rows }
      '7' { Do-Query (Read-Host 'SELECT') $Rows }
      '8' { Do-Databases }
      '0' { exit 0 }
      default { Write-Host 'Choose a number from the list.' }
    }
  }
}
