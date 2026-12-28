# What the justfile does with Nix, on Windows without it. Call it as .\windows in the directory above.
param([string]$Command = "help", [string]$Name = "widgets")
$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot
$sdlVersion = "3.4.22"
$sdlHash = "274A51D063F1E66DC4A529AF80E52E5F9DE382BE3F045B84F0560D76B277F417"

function Get-Sdl {
    if (Test-Path "$root\SDL3.dll") { return }
    Write-Host "Downloading SDL $sdlVersion"
    $folder = Join-Path ([IO.Path]::GetTempPath()) ("raclette-sdl-" + [guid]::NewGuid())
    New-Item -ItemType Directory $folder | Out-Null
    try {
        $ProgressPreference = "SilentlyContinue"    # its bar makes downloads slow
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -OutFile "$folder\sdl.zip" `
            "https://github.com/libsdl-org/SDL/releases/download/release-$sdlVersion/SDL3-$sdlVersion-win32-x64.zip"
        if ((Get-FileHash "$folder\sdl.zip" -Algorithm SHA256).Hash -ne $sdlHash) { throw "The SDL that was downloaded is not the one expected." }
        Expand-Archive "$folder\sdl.zip" "$folder\sdl"
        Copy-Item "$folder\sdl\LICENSE.txt" "$root\SDL3-LICENSE.txt"
        Copy-Item "$folder\sdl\SDL3.dll" "$root\SDL3.dll"
    } finally { Remove-Item -Recurse -Force $folder }
}

function Invoke-Lisp([string[]]$Files, [string[]]$Options = @("--non-interactive"), [string[]]$Arguments = @()) {
    if (-not (Get-Command sbcl -ErrorAction SilentlyContinue)) {
        throw "SBCL was not found. Install it, with 'winget install SBCL.SBCL' or from https://www.sbcl.org, and open a new terminal."
    }
    $load = @("$PSScriptRoot\windows.lisp") + ($Files | ForEach-Object { "$root\$_" }) | ForEach-Object { "--load"; $_ }
    & sbcl --noinform @Options --no-userinit @load --end-toplevel-options @Arguments
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

# SBCL saves an executable in the directory it is in.
Push-Location $root
try {
    switch ($Command) {
        "setup"     { Get-Sdl; Invoke-Lisp @() }
        "run"       { Get-Sdl; Invoke-Lisp "scripts\run-example.lisp" -Arguments $Name }
        "dev"       { Get-Sdl; Invoke-Lisp "dev.lisp" -Options @() }
        "test"      { Invoke-Lisp "test.lisp" }
        "test-gl"   { Get-Sdl; Invoke-Lisp "tests\gl.lisp" }
        "build"     { Get-Sdl; Invoke-Lisp "build.lisp"; Write-Host "raclette-examples.exe needs SDL3.dll beside it." }
        "pictures"  { Invoke-Lisp "scripts\example-pictures.lisp" }
        "reference" { Invoke-Lisp "scripts\reference.lisp" }
        default {
            Write-Host @"
.\windows setup       get SDL3 and the Lisp libraries; the others do so too, if need be
.\windows run NAME    open an example, e.g. .\windows run workbench
.\windows dev         start a Lisp with the examples and a Slynk server for Emacs
.\windows test        run the tests
.\windows test-gl     compare OpenGL with the software renderer; opens windows
.\windows build       save the examples as raclette-examples.exe
.\windows pictures    draw the pictures in docs/images
.\windows reference   write docs/reference.md from the docstrings
"@
            if ($Command -ne "help") { exit 1 }
        }
    }
} finally { Pop-Location }
