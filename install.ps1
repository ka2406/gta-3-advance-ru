# Русификатор мода GTA Advance PC (ремейк Brian02) для GTA III.
# Собирает text\american.gxt из файлов мода, вашей русской GTA III и translations.tsv.
param(
    [Parameter(Mandatory = $true)][string]$ModGame,      # папка с установленным модом
    [string]$RussianGame,                                # папка вашей русской GTA III
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'

$ModGame = (Resolve-Path -LiteralPath $ModGame).Path
$backup  = Join-Path $ModGame '_ru_backup'
$target  = Join-Path $ModGame 'text\american.gxt'
$font    = Join-Path $ModGame 'models\fonts.txd'
$asi     = Join-Path $ModGame 'scripts\rusupport.asi'
$plugin  = Join-Path $ModGame 'plugins\wm_lcchs.asi'
$modGxt  = Join-Path $ModGame 'plugins\wm_lcchs\wm_lcchs.gxt'

if (Get-Process gta3 -ErrorAction SilentlyContinue) { throw 'Закройте игру (процесс gta3.exe) и запустите установку снова.' }

if ($Uninstall) {
    if (-not (Test-Path -LiteralPath $backup)) { throw "Нет папки с резервной копией: $backup" }
    Copy-Item -LiteralPath (Join-Path $backup 'american.gxt') $target -Force
    Copy-Item -LiteralPath (Join-Path $backup 'fonts.txd') $font -Force
    Copy-Item -LiteralPath (Join-Path $backup 'wm_lcchs.asi') $plugin -Force
    $oldAsi = Join-Path $backup 'rusupport.asi'
    if (Test-Path -LiteralPath $oldAsi) { Copy-Item -LiteralPath $oldAsi $asi -Force }
    elseif (Test-Path -LiteralPath $asi) { Remove-Item -LiteralPath $asi }
    Remove-Item -LiteralPath $backup -Recurse
    Write-Host 'Русификатор удалён, файлы мода восстановлены.'
    return
}

if (-not $RussianGame) { throw 'Укажите -RussianGame: папку вашей русской GTA III.' }
$RussianGame = (Resolve-Path -LiteralPath $RussianGame).Path
if (Test-Path -LiteralPath $backup) { throw 'Русификатор уже установлен. Сначала запустите с ключом -Uninstall.' }

$ruGxt  = Join-Path $RussianGame 'text\american.gxt'
$enGxt  = Join-Path $RussianGame 'text\english.gxt'
$ruFont = Join-Path $RussianGame 'models\fonts.txd'
$ruAsi  = Join-Path $RussianGame 'scripts\rusupport.asi'
$tsv    = Join-Path $PSScriptRoot 'translations.tsv'
foreach ($f in $target, $font, $plugin, $modGxt, $ruGxt, $enGxt, $ruFont, $ruAsi, $tsv) {
    if (-not (Test-Path -LiteralPath $f)) { throw "Не найден файл: $f" }
}

function Read-Gxt([string]$path) {
    $b = [IO.File]::ReadAllBytes($path)
    if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -ne 'TKEY') { throw "Это не GXT от GTA III: $path" }
    $keySize = [BitConverter]::ToInt32($b, 4)
    $dataStart = 16 + $keySize
    $text = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
    $rawKeys = @{}
    for ($i = 8; $i -lt 8 + $keySize; $i += 12) {
        $key = [Text.Encoding]::ASCII.GetString($b, $i + 4, 8).Split([char]0)[0]
        $start = $dataStart + [BitConverter]::ToInt32($b, $i)
        $end = $start
        while ([BitConverter]::ToUInt16($b, $end) -ne 0) { $end += 2 }
        $text[$key] = [Text.Encoding]::Unicode.GetString($b, $start, $end - $start)
        $raw = New-Object byte[] 8
        [Array]::Copy($b, $i + 4, $raw, 0, 8)
        $rawKeys[$key] = $raw
    }
    return @{ Text = $text; RawKeys = $rawKeys }
}

function Write-Gxt([string]$path, $text, $rawKeys) {
    $keys = New-Object IO.MemoryStream
    $data = New-Object IO.MemoryStream
    foreach ($key in $text.Keys) {
        $keys.Write([BitConverter]::GetBytes([int]$data.Length), 0, 4)
        $keys.Write($rawKeys[$key], 0, 8)
        $bytes = [Text.Encoding]::Unicode.GetBytes($text[$key] + [char]0)
        $data.Write($bytes, 0, $bytes.Length)
    }
    $out = New-Object IO.MemoryStream
    foreach ($part in @(
            [Text.Encoding]::ASCII.GetBytes('TKEY'), [BitConverter]::GetBytes([int]$keys.Length), $keys.ToArray(),
            [Text.Encoding]::ASCII.GetBytes('TDAT'), [BitConverter]::GetBytes([int]$data.Length), $data.ToArray())) {
        $out.Write($part, 0, $part.Length)
    }
    [IO.File]::WriteAllBytes($path, $out.ToArray())
}

# Управляющие метки вида ~h~ должны совпадать, иначе игра покажет текст неверно.
function Get-Tokens([string]$s) { ([regex]::Matches($s, '~[^~]*~') | ForEach-Object Value | Sort-Object) -join '' }

# Кодировка шрифта rusupport: А..я = 0x80..0xBF. Буква "ё" заменяется на "е".
function ConvertTo-GameText([string]$s) {
    -join ($s.ToCharArray() | ForEach-Object {
            $c = [int]$_
            if ($c -eq 0x401) { $c = 0x415 } elseif ($c -eq 0x451) { $c = 0x435 }
            if ($c -ge 0x410 -and $c -le 0x44F) { [char]($c - 0x410 + 0x80) }
            elseif ($c -lt 128) { [char]$c }
            else { throw "Недопустимый символ (код $c) в строке: $s" }
        })
}

$mod = Read-Gxt $modGxt
$ru  = (Read-Gxt $ruGxt).Text
$en  = (Read-Gxt $enGxt).Text
$result = New-Object Collections.Specialized.OrderedDictionary ([StringComparer]::Ordinal)
$fromGame = 0

foreach ($key in $mod.Text.Keys) {
    $s = $mod.Text[$key]
    $sameAsOriginal = $en.Contains($key) -and $ru.Contains($key) -and $en[$key].Trim() -ceq $s.Trim() -and
        (Get-Tokens $ru[$key]) -ceq (Get-Tokens $s) -and $ru[$key] -match '[\u0080-ÿ]'
    if ($sameAsOriginal) { $result[$key] = $ru[$key]; $fromGame++; continue }
    $clean = $s.Replace([string][char]0x2019, "'").Replace([string][char]0xFF01, '!').Replace([string][char]0xFF0C, ',') -replace '[^\x00-\x7F]', ' '
    # Пункты меню берутся из вашей русской игры.
    if ($key -cmatch '^FE' -and $ru.Contains($key) -and $clean -ceq $s -and (Get-Tokens $ru[$key]) -ceq (Get-Tokens $s)) {
        $result[$key] = $ru[$key]; $fromGame++
    }
    else { $result[$key] = $clean }
}

$translated = 0
$skipped = @()
foreach ($line in Get-Content -LiteralPath $tsv -Encoding UTF8) {
    if (-not $line) { continue }
    $key, $value = $line -split "`t", 2
    if (-not $result.Contains($key) -or (Get-Tokens $result[$key]) -cne (Get-Tokens $value)) { $skipped += $key; continue }
    $result[$key] = ConvertTo-GameText $value
    $translated++
}

# Резервная копия делается только после того, как все файлы прочитаны без ошибок.
New-Item -ItemType Directory $backup | Out-Null
Copy-Item -LiteralPath $target (Join-Path $backup 'american.gxt')
Copy-Item -LiteralPath $font (Join-Path $backup 'fonts.txd')
Copy-Item -LiteralPath $plugin (Join-Path $backup 'wm_lcchs.asi')
if (Test-Path -LiteralPath $asi) { Copy-Item -LiteralPath $asi (Join-Path $backup 'rusupport.asi') }

Write-Gxt $target $result $mod.RawKeys
Copy-Item -LiteralPath $ruFont $font -Force
New-Item -ItemType Directory (Split-Path $asi) -Force | Out-Null
Copy-Item -LiteralPath $ruAsi $asi -Force
Remove-Item -LiteralPath $plugin

Write-Host "Готово. Строк всего: $($result.Count); из вашей игры: $fromGame; из translations.tsv: $translated."
if ($skipped.Count) { Write-Host "Пропущены (другая версия мода?): $($skipped -join ', ')" }
Write-Host 'В настройках игры должен быть выбран язык American. Откат: тот же скрипт с ключом -Uninstall.'
