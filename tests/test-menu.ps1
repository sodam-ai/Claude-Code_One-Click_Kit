# ============================================================
#  menu.ps1 시험 (가짜 폴더에서만 동작)
#  실행: powershell -NoProfile -ExecutionPolicy Bypass -File tests\test-menu.ps1
#  실제 설정 폴더·실제 Claude·npm 은 건드리지 않습니다.
# ============================================================
param([string]$Only = '')

$kit  = Split-Path $PSScriptRoot -Parent
$menu = Join-Path $kit 'menu.ps1'

# menu.ps1 의 함수만 읽어 온다 (메인 메뉴 반복은 실행하지 않음)
$src = Get-Content -LiteralPath $menu -Raw -Encoding UTF8
$perr = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput($src, [ref]$null, [ref]$perr)
if ($perr.Count) { "menu.ps1 문법 오류 $($perr.Count)건"; exit 1 }
foreach ($fn in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $false)) {
    Invoke-Expression $fn.Extent.Text
}
$script:KitDir = $kit

# --- 가짜 입출력 ------------------------------------------------
$script:out     = New-Object System.Collections.ArrayList
$script:answers = New-Object System.Collections.Queue
$script:procs   = @()
function Clear-Host {}
function Write-Host { param([Parameter(Position = 0)]$Object, $ForegroundColor, $BackgroundColor) [void]$script:out.Add("$Object") }
function Read-Host { param($Prompt) if ($script:answers.Count) { $script:answers.Dequeue() } else { '' } }
function Wait-Key {}
function Get-Process { $script:procs }
function cmd {}                       # npm uninstall 을 절대 실제로 실행하지 않는다
function claude { $global:LASTEXITCODE = $script:claudeExit }
$script:claudeExit = 0

$saved = @{}
foreach ($n in 'USERPROFILE', 'APPDATA', 'CLAUDE_CONFIG_DIR', 'PATH') { $saved[$n] = [Environment]::GetEnvironmentVariable($n) }
$root = Join-Path $PSScriptRoot ('.tmp-' + [guid]::NewGuid().ToString('N').Substring(0, 8))

$script:fail = 0
$script:pass = 0
function Check($name, $cond) {
    if ($cond) { $script:pass++ } else { $script:fail++; [Console]::WriteLine("  FAIL  $name") }
}
function New-File($path, $text = 'x') {
    New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent) | Out-Null
    [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false))
}
function Said($pattern) { [bool](@($script:out | Where-Object { $_ -like "*$pattern*" }).Count) }
function Backups($path) { @(Get-Item -Force -Path ($path + '.backup-*') -ErrorAction SilentlyContinue) }

# 시험마다 새 가짜 PC 를 만든다
function New-FakePc([switch]$MovedConfig) {
    $b = Join-Path $root ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $script:fakeHome = Join-Path $b 'home'
    $script:fakeApp  = Join-Path $b 'appdata'
    $env:USERPROFILE = $script:fakeHome
    $env:APPDATA     = $script:fakeApp
    $env:PATH        = "$env:WINDIR\System32"
    $script:nativeBin = Join-Path $script:fakeHome '.local\bin'
    $script:exe       = Join-Path $script:nativeBin 'claude.exe'
    $script:share     = Join-Path $script:fakeHome '.local\share\claude'
    New-File $script:exe
    New-File (Join-Path $script:share 'v\data.bin')
    $script:dotClaude = Join-Path $script:fakeHome '.claude'
    $script:homeJson  = Join-Path $script:fakeHome '.claude.json'
    New-File (Join-Path $script:dotClaude 'agents\mine.md') 'my agent'
    New-File (Join-Path $script:dotClaude 'settings.json') '{}'
    New-File (Join-Path $script:dotClaude 'projects\p.jsonl')
    New-File $script:homeJson '{}'
    if ($MovedConfig) {
        $script:cfg = Join-Path $script:fakeApp 'claude-code'
        New-File (Join-Path $script:cfg '.claude.json') '{}'
        New-File (Join-Path $script:cfg '.credentials.json') 'secret'
        $env:CLAUDE_CONFIG_DIR = $script:cfg
    } else {
        $script:cfg = $script:dotClaude
        $env:CLAUDE_CONFIG_DIR = $null
    }
    $script:out.Clear()
    $script:answers.Clear()
    $script:procs = @()
    $script:claudeExit = 0
}
# 가짜 폴더를 벗어난 상태로는 절대 제거 함수를 부르지 않는다
function Start-Uninstall([string[]]$keys) {
    foreach ($p in $env:USERPROFILE, $env:APPDATA, $script:nativeBin, $env:CLAUDE_CONFIG_DIR) {
        if ($p -and -not $p.StartsWith($root) -and -not $script:allowOutside) { throw "시험 중단: 가짜 폴더 밖 경로 $p" }
    }
    foreach ($k in $keys) { $script:answers.Enqueue($k) }
    Invoke-Uninstall
}

function Run($name, [scriptblock]$body) {
    if ($Only -and $name -notlike "$Only*") { return }
    try { & $body } catch { $script:fail++; [Console]::WriteLine("  FAIL  $name : $($_.Exception.Message)") }
}

# ============================================================
#  1단계: 제거 안전
# ============================================================
Run 'U1 설정 폴더를 옮긴 PC: 실제 설정만 보관, ~\.claude 는 그대로' {
    New-FakePc -MovedConfig
    Start-Uninstall '2', 'Y'
    Check 'U1 실제 설정 폴더가 원래 자리에 없음' (-not (Test-Path $script:cfg))
    $b = Backups $script:cfg
    Check 'U1 보관 폴더 1개' ($b.Count -eq 1)
    Check 'U1 보관 폴더 안에 로그인 파일 보존' ($b.Count -eq 1 -and (Test-Path (Join-Path $b[0].FullName '.credentials.json')))
    Check 'U1 ~\.claude 에이전트 그대로' (Test-Path (Join-Path $script:dotClaude 'agents\mine.md'))
    Check 'U1 ~\.claude.json 그대로' (Test-Path $script:homeJson)
    Check 'U1 프로그램 제거' (-not (Test-Path $script:exe) -and -not (Test-Path $script:share))
}
Run 'U2 기본 PC: .claude 와 .claude.json 을 지우지 않고 보관' {
    New-FakePc
    Start-Uninstall '2', 'Y'
    $b = Backups $script:dotClaude
    Check 'U2 폴더 보관' ($b.Count -eq 1 -and (Get-Content -Raw (Join-Path $b[0].FullName 'agents\mine.md')) -eq 'my agent')
    Check 'U2 .claude.json 보관' ((Backups $script:homeJson).Count -eq 1)
    Check 'U2 원래 자리 비움' (-not (Test-Path $script:dotClaude) -and -not (Test-Path $script:homeJson))
}
Run 'U3 N 을 누르면 아무것도 안 바뀜' {
    New-FakePc
    Start-Uninstall '2', 'N'
    Check 'U3 프로그램 남음' (Test-Path $script:exe)
    Check 'U3 설정 남음' (Test-Path (Join-Path $script:dotClaude 'agents\mine.md'))
    Check 'U3 보관 폴더 없음' ((Backups $script:dotClaude).Count -eq 0)
}
Run 'U4 Claude 가 켜져 있으면 중단' {
    New-FakePc
    $script:procs = @([pscustomobject]@{ Path = $script:exe })
    Start-Uninstall '2', 'Y'
    Check 'U4 프로그램 남음' (Test-Path $script:exe)
    Check 'U4 설정 남음' (Test-Path $script:dotClaude)
    Check 'U4 이유 안내' (Said '켜져')
}
Run 'U4b 데스크톱 앱의 claude.exe 는 막지 않음' {
    New-FakePc
    $script:procs = @([pscustomobject]@{ Path = 'C:\SomewhereElse\Claude\claude.exe' })
    Start-Uninstall '1'
    Check 'U4b 제거 진행' (-not (Test-Path $script:exe))
}
Run 'U5 설정 폴더 값이 위험하면 아무것도 안 바꿈' {
    New-FakePc
    $env:CLAUDE_CONFIG_DIR = $script:fakeHome
    Start-Uninstall '2', 'Y'
    Check 'U5 사용자 폴더 그대로' (Test-Path (Join-Path $script:dotClaude 'agents\mine.md'))
    Check 'U5 프로그램 남음' (Test-Path $script:exe)
    Check 'U5 보관 없음' ((Backups $script:fakeHome).Count -eq 0)
}
Run 'U6 삭제가 실패하면 완료라고 하지 않음' {
    New-FakePc
    $lock = [IO.File]::Open($script:exe, 'Open', 'Read', 'None')
    try { Start-Uninstall '1' } finally { $lock.Close() }
    Check 'U6 파일 남음' (Test-Path $script:exe)
    Check 'U6 완료 문구 없음' (-not (Said '프로그램 제거 완료'))
    Check 'U6 실패 안내' (Said '지우지 못했')
}
Run 'U7 설정 폴더가 사용 중이면 프로그램도 안 지움' {
    New-FakePc -MovedConfig
    $lock = [IO.File]::Open((Join-Path $script:cfg '.claude.json'), 'Open', 'Read', 'None')
    try { Start-Uninstall '2', 'Y' } finally { $lock.Close() }
    Check 'U7 설정 폴더 그대로' (Test-Path (Join-Path $script:cfg '.credentials.json'))
    Check 'U7 프로그램 남음' (Test-Path $script:exe)
}
Run 'U8 [1] 은 설정을 건드리지 않음' {
    New-FakePc
    Start-Uninstall '1'
    Check 'U8 프로그램 제거' (-not (Test-Path $script:exe))
    Check 'U8 설정 그대로' ((Test-Path $script:dotClaude) -and (Test-Path $script:homeJson))
}
Run 'U9 잘못된 입력은 아무것도 안 함' {
    New-FakePc
    Start-Uninstall '9'
    Check 'U9 그대로' ((Test-Path $script:exe) -and (Test-Path $script:dotClaude))
}
Run 'S1 위험한 경로는 모두 거부' {
    New-FakePc
    $plain = Join-Path $root 'plain-project'
    New-File (Join-Path $plain 'projects\a.txt')
    Check 'S1 드라이브 전체' ($null -ne (Test-ConfigDirUnsafe 'D:\'))
    Check 'S1 사용자 폴더' ($null -ne (Test-ConfigDirUnsafe $script:fakeHome))
    Check 'S1 사용자 폴더의 상위' ($null -ne (Test-ConfigDirUnsafe (Split-Path $script:fakeHome -Parent)))
    Check 'S1 키트 폴더의 상위' ($null -ne (Test-ConfigDirUnsafe (Split-Path $kit -Parent)))
    Check 'S1 상대 경로' ($null -ne (Test-ConfigDirUnsafe '.claude'))
    Check 'S1 .. 로 사용자 폴더 가리킴' ($null -ne (Test-ConfigDirUnsafe (Join-Path $script:dotClaude '..')))
    Check 'S1 Claude 폴더가 아닌 곳' ($null -ne (Test-ConfigDirUnsafe $plain))
    Check 'S1 정상 .claude 는 허용' ($null -eq (Test-ConfigDirUnsafe $script:dotClaude))
}
Run 'P1 업데이트가 실패하면 완료라고 하지 않음' {
    New-FakePc
    $script:claudeExit = 1
    Invoke-Update
    Check 'P1 완료 문구 없음' (-not (Said '완료'))
    Check 'P1 실패 안내' (Said '못했')
}
Run 'F1 설정 폴더를 옮긴 PC 에서도 폴더 목록이 보임' {
    New-FakePc
    $custom = Join-Path $root 'my-claude-dir'
    $proj = Join-Path $root 'work\started'
    New-Item -ItemType Directory -Force $custom, $proj | Out-Null
    New-File (Join-Path $custom '.claude.json') ('{"projects":{"' + $proj.Replace('\', '/') + '":{}}}')
    $env:CLAUDE_CONFIG_DIR = $custom
    Check 'F1 목록에 있음' (@(Get-ProjectFolders | Where-Object { $_.Path -eq $proj }).Count -eq 1)
}

# 다른 방법(WinGet 등)으로 설치한 claude 가 PATH 에 남아 있는 PC
function Add-OtherInstall($rel) {
    $d = Join-Path $script:fakeHome $rel
    New-File (Join-Path $d 'claude.cmd') '@exit /b 0'
    $env:PATH = "$d;$env:PATH"
    return (Join-Path $d 'claude.cmd')
}
Run 'U10 다른 설치가 남으면 완료라고 하지 않고 위치를 알려줌' {
    New-FakePc
    $other = Add-OtherInstall 'winget'
    Start-Uninstall '1'
    Check 'U10 완료 문구 없음' (-not (Said '프로그램 제거 완료'))
    Check 'U10 위치 안내' (Said $other)
    Check 'U10 남의 설치는 안 지움' (Test-Path $other)
}
Run 'U11 다른 설치의 Claude 가 켜져 있어도 중단' {
    New-FakePc
    $other = Add-OtherInstall 'winget'
    $script:procs = @([pscustomobject]@{ Path = (Join-Path (Split-Path $other) 'claude.exe') })
    Start-Uninstall '2', 'Y'
    Check 'U11 설정 남음' (Test-Path $script:dotClaude)
    Check 'U11 프로그램 남음' (Test-Path $script:exe)
}
Run 'U12 데스크톱 앱 별칭(WindowsApps)은 설치로 세지 않음' {
    New-FakePc
    $null = Add-OtherInstall 'WindowsApps'
    Start-Uninstall '1'
    Check 'U12 완료' (Said '프로그램 제거 완료')
}
Run 'S2 프로그램과 함께 지워지는 위치의 설정은 거부' {
    New-FakePc
    Check 'S2 프로그램 폴더 안' ($null -ne (Test-ConfigDirUnsafe (Join-Path $script:share '.claude')))
    Check 'S2 npm 폴더 안' ($null -ne (Test-ConfigDirUnsafe (Join-Path $script:fakeApp 'npm\node_modules\x\.claude')))
}

# ============================================================
#  2단계: 폴더 목록
# ============================================================
# 가짜 PC 에 'Claude 로 켠 폴더'와 '훅이 등록한 폴더'를 만든다
function New-FakeFolders($started, $hooked) {
    $base = Join-Path $root ([guid]::NewGuid().ToString('N').Substring(0, 8))
    $age = 0
    $make = {
        param($rel)
        $d = Join-Path $base $rel
        New-Item -ItemType Directory -Force $d | Out-Null
        $d
    }
    $s = @($started | ForEach-Object { & $make $_ })
    $h = @($hooked  | ForEach-Object { & $make $_ })
    foreach ($d in $s + $h) { $age++; (Get-Item -LiteralPath $d).LastWriteTime = (Get-Date).AddHours(-100 + $age) }
    $json = '{"projects":{' + (($s | ForEach-Object { '"' + $_.Replace('\', '/') + '":{}' }) -join ',') + '}}'
    New-File (Join-Path $script:fakeHome '.claude.json') $json
    New-File (Join-Path $script:fakeApp 'claude-code\menu-extra-folders.txt') ($h -join "`r`n")
    return @{ Started = $s; Hooked = $h }
}

Run 'L1 기본은 Claude 로 켠 폴더만, 전체 보기는 모두' {
    New-FakePc
    $f = New-FakeFolders 'aaa' 'bbb', 'ccc'
    $all = @(Get-ProjectFolders)
    Check 'L1 전체는 3개' ($all.Count -eq 3)
    $v = @(Select-VisibleFolders $all $false)
    Check 'L1 기본은 1개' ($v.Count -eq 1 -and $v[0].Path -eq $f.Started[0])
    Check 'L1 전체 보기 3개' (@(Select-VisibleFolders $all $true).Count -eq 3)
}
Run 'L2 켠 기록이 하나도 없으면 전부 보여준다' {
    New-FakePc
    $null = New-FakeFolders @() 'bbb', 'ccc'
    Check 'L2 2개' (@(Select-VisibleFolders @(Get-ProjectFolders) $false).Count -eq 2)
}
Run 'L3 이름이 같은 폴더는 상위 폴더 이름을 붙인다' {
    New-FakePc
    $null = New-FakeFolders 'shop\web', 'blog\web', 'solo' @()
    $labels = @(Build-FolderEntries @(Get-ProjectFolders) @(@{ Prop = 'Name'; Desc = $false }) 0 | Where-Object { $_.Kind -eq 'folder' }).Label
    Check 'L3 shop 표시' ($labels -contains 'web  (shop)')
    Check 'L3 blog 표시' ($labels -contains 'web  (blog)')
    Check 'L3 하나뿐인 이름은 그대로' ($labels -contains 'solo')
}
Run 'L4 번호 입력 화면: A 로 전체 보기' {
    New-FakePc
    $f = New-FakeFolders 'aaa' 'bbb'
    $script:answers.Enqueue('1')
    Check 'L4 A 없이 1번 = 켠 폴더' ((Select-StartFolder-Typed @(Get-ProjectFolders)) -eq $f.Started[0])
    Check 'L4 남은 개수 안내' (Said '1개 더')
    $script:answers.Enqueue('A'); $script:answers.Enqueue('1')
    Check 'L4 A 뒤 1번 = 더 최근의 훅 폴더' ((Select-StartFolder-Typed @(Get-ProjectFolders)) -eq $f.Hooked[0])
}
Run 'L5 목록 파일은 읽기만 한다' {
    New-FakePc
    $null = New-FakeFolders 'aaa' 'bbb'
    $file = Join-Path $script:fakeApp 'claude-code\menu-extra-folders.txt'
    $before = (Get-FileHash -LiteralPath $file).Hash
    $script:answers.Enqueue('A'); $script:answers.Enqueue('')
    $null = Select-StartFolder-Typed @(Get-ProjectFolders)
    Check 'L5 파일 그대로' ((Get-FileHash -LiteralPath $file).Hash -eq $before)
}

# ============================================================
#  3단계: 화면·설치·경계값
# ============================================================
function Get-Width($s) { $w = 0; foreach ($c in $s.ToCharArray()) { if ([int]$c -ge 0x1100) { $w += 2 } else { $w++ } }; return $w }

Run 'V1 폴더 화면의 안내 문구는 80칸 창에서 접히지 않는다' {
    New-FakePc
    $entries = Build-FolderEntries @() @(@{ Prop = 'Name'; Desc = $false }) 0
    Render-FolderPicker $entries 1 0 10 3 $false '생성 오래된순'
    $wide = @($script:out | Where-Object { $_ -match 'Esc|S:|A:|정렬' } | Where-Object { (Get-Width $_) -gt 79 })
    Check 'V1 79칸 이하' ($wide.Count -eq 0)
    Check 'V1 안내 내용 유지' ((Said 'Esc') -and (Said 'S: 정렬') -and (Said 'A: 전체') -and (Said '생성 오래된순'))
}
Run 'V2 접히는 줄만큼 목록 칸을 줄인다' {
    New-FakePc
    Check 'V2 안내 두 줄' ((Get-PickerHeight 30 120 0 'D:\a') -eq 29)
    Check 'V2 남은 개수 줄' ((Get-PickerHeight 30 120 5 'D:\a') -eq 28)
    Check 'V2 긴 경로는 한 줄 더' ((Get-PickerHeight 30 80 0 ('D:\' + ('a' * 90))) -eq 28)
}
Run 'I1 설치 스크립트가 exit 로 실패해도 메뉴는 살아 있다' {
    New-FakePc
    function Has-Claude { $false }
    $script:inMenu = $false
    $script:childArgs = ''
    function Invoke-RestMethod { $script:inMenu = $true }
    function powershell { $script:childArgs = "$args"; $global:LASTEXITCODE = 1 }
    Invoke-Install
    Check 'I1 메뉴 안에서 실행하지 않음' (-not $script:inMenu)
    Check 'I1 공식 주소를 별도 창 과정으로 실행' ($script:childArgs -like '*irm https://claude.ai/install.ps1 | iex*')
    Check 'I1 실패 안내' (Said '설치 실패')
}
Run 'W1 Windows 와 이름 앞부분만 같은 폴더는 목록에 남는다' {
    New-FakePc
    $f = New-FakeFolders 'Win\sys', 'Win-projects' @()
    $old = $env:WINDIR
    try { $env:WINDIR = Split-Path $f.Started[0] -Parent; $names = @(Get-ProjectFolders).Name }
    finally { $env:WINDIR = $old }
    Check 'W1 Win-projects 만' (@($names).Count -eq 1 -and $names -contains 'Win-projects')
}
Run 'T1 설정에 경로가 있어도 신뢰 기록을 읽는다' {
    New-FakePc
    New-File $script:homeJson '{"projects":{"D:/p":{"mcpServers":{"x":{"command":"C:/t/x.exe"}},"hasTrustDialogAccepted":true},"D:/r":{"h":[]},"D:/s":{"hasTrustDialogAccepted":true}}}'
    Check 'T1 p 는 신뢰됨' (Test-FolderTrusted 'D:\p')
    Check 'T1 r 은 다음 폴더 값을 가져오지 않음' (-not (Test-FolderTrusted 'D:\r'))
}
Run 'B1 사용자 폴더 이름에 [ ] 가 있어도 프로그램을 지운다' {
    New-FakePc
    $script:fakeHome  = Join-Path $root 'u [1]\home'
    $env:USERPROFILE  = $script:fakeHome
    $script:nativeBin = Join-Path $script:fakeHome '.local\bin'
    $exe  = Join-Path $script:nativeBin 'claude.exe'
    $data = Join-Path $script:fakeHome '.local\share\claude'
    [void][IO.Directory]::CreateDirectory($script:nativeBin)
    [void][IO.Directory]::CreateDirectory("$data\v")
    [IO.File]::WriteAllText($exe, 'x')
    Start-Uninstall '1'
    Check 'B1 실행 파일 삭제' (-not (Test-Path -LiteralPath $exe))
    Check 'B1 프로그램 폴더 삭제' (-not (Test-Path -LiteralPath $data))
}

Run 'B2 menu.ps1 이 없으면 시작 파일이 말없이 닫히지 않는다' {
    $d = Join-Path $root 'bat only'
    New-Item -ItemType Directory -Force $d | Out-Null
    Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) 'Claude-Code_One-Click_Kit.bat') $d
    #  시험이 PATH 를 바꿔 두므로 진짜 powershell 을 찾도록 다시 넣는다
    $env:PATH = "$env:SystemRoot\System32;$env:SystemRoot\System32\WindowsPowerShell\v1.0"
    $text = (cmd.exe /c "`"$(Join-Path $d 'Claude-Code_One-Click_Kit.bat')`" < nul 2>&1") -join "`n"
    Check 'B2 안내 문구' ($text -match 'Could not start the menu')
}

# ============================================================
foreach ($n in $saved.Keys) { [Environment]::SetEnvironmentVariable($n, $saved[$n]) }
if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue }
[Console]::WriteLine("결과: 통과 $($script:pass), 실패 $($script:fail)")
if ($script:fail) { exit 1 } else { exit 0 }
