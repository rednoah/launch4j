<#
Builds launchers with Launch4j and runs them with a bundled runtime. Needs a JDK in the PATH.

  test\integration-test.ps1 -LlvmMingw C:\llvm-mingw    builds x64 and arm64 into target\test
  test\integration-test.ps1 -Arch x64                   runs the x64 launchers on this machine

Use both parameters to build and run in one go.
#>
param(
	[string] $LlvmMingw,
	[ValidateSet('x64', 'arm64')] [string] $Arch
)

$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot
$target = Join-Path $root 'target\test'
$configs = 'console', 'gui', 'classpath'
$script:failures = 0

# PowerShell does not stop if a program fails
function Invoke-Program([string] $Program, [string[]] $Arguments) {
	& $Program @Arguments
	if ($LASTEXITCODE -ne 0) {
		throw "$Program failed with exit code $LASTEXITCODE"
	}
}

function Test-Value([string] $Name, $Expected, $Actual) {
	if ($Expected -eq $Actual) {
		Write-Host "  ok      $Name"
	} else {
		Write-Host "  FAILED  ${Name}: expected <$Expected> but was <$Actual>"
		$script:failures++
	}
}

function Build-Launchers([string] $BuildArch, [string] $BinDir) {
	$dir = Join-Path $target $BuildArch
	New-Item -ItemType Directory -Force "$dir\jar", "$target\classes" | Out-Null

	Invoke-Program javac @('--release', '8', '-Xlint:-options', '-d', "$target\classes", "$root\test\TestApp.java")
	Invoke-Program jar @('cfe', "$dir\jar\test.jar", 'TestApp', '-C', "$target\classes", 'TestApp.class')

	# A second jar that is only found if the classpath wildcard is expanded completely
	Set-Content "$target\extra.txt" '1'
	Invoke-Program jar @('cf', "$dir\jar\extra.jar", '-C', $target, 'extra.txt')

	foreach ($config in $configs) {
		Copy-Item "$root\test\$config.xml" $dir
		Invoke-Program java @("-Dlaunch4j.arch=$BuildArch", "-Dlaunch4j.bindir=$BinDir", '-jar', "$root\launch4j.jar", "$dir\$config.xml")
		if (-not (Test-Path "$dir\$config.exe")) {
			throw "$config.exe was not created for $BuildArch"
		}
	}
}

function Test-Launcher([string] $Config) {
	Write-Host "$Config.exe ($Arch)"
	$dir = Join-Path $target $Arch
	$failuresBefore = $script:failures
	Remove-Item "$dir\output.txt", "$dir\launch4j.log" -ErrorAction SilentlyContinue

	# Machine field of the PE header
	$pe = [IO.File]::ReadAllBytes("$dir\$Config.exe")
	$machine = [BitConverter]::ToUInt16($pe, [BitConverter]::ToInt32($pe, 0x3C) + 4)
	$expectedMachine = if ($Arch -eq 'arm64') { 0xAA64 } else { 0x8664 }
	Test-Value 'machine type' $expectedMachine $machine

	# ProcessStartInfo passes the arguments as written and also waits for GUI programs
	$umlaut = [char] 0xFC
	$info = New-Object Diagnostics.ProcessStartInfo
	$info.FileName = "$dir\$Config.exe"
	$info.Arguments = "--l4j-debug-all plain `"with space`" $umlaut"
	$info.WorkingDirectory = $target
	$info.UseShellExecute = $false
	$info.RedirectStandardOutput = $true

	$process = [Diagnostics.Process]::Start($info)
	$stdout = $process.StandardOutput.ReadToEndAsync()

	# An error in a GUI launcher opens a message box that nobody can close
	if ($process.WaitForExit(60000)) {
		Test-Value 'exit code' 7 $process.ExitCode
		if ($Config -ne 'gui') {
			Test-Value 'console output' 'Hello from Java' $stdout.Result.Trim()
		}
	} else {
		$process.Kill()
		Test-Value 'finished in time' $true $false
	}

	$output = @{}
	if (Test-Path "$dir\output.txt") {
		foreach ($line in Get-Content "$dir\output.txt" -Encoding UTF8) {
			$key, $value = $line -split '=', 2
			$output[$key] = $value
		}
	}

	$expectedJavaArch = if ($Arch -eq 'arm64') { 'aarch64' } else { 'amd64' }
	Test-Value 'Java architecture' $expectedJavaArch $output['arch']
	Test-Value 'arguments' "[plain, with space, $umlaut]" $output['args']
	Test-Value 'bundled runtime' "$dir\jre" $output['home']
	if ($Config -eq 'classpath') {
		Test-Value 'classpath wildcard' 'true' $output['extra']
	}

	$log = ''
	if (Test-Path "$dir\launch4j.log") {
		$log = Get-Content "$dir\launch4j.log" -Raw
	}
	Test-Value 'log written' $true $log.Contains('Launcher args:')
	Test-Value 'java -version not called' $false $log.Contains('Create process:')

	if ($script:failures -gt $failuresBefore) {
		Write-Host $log
	}
}

if (-not $LlvmMingw -and -not $Arch) {
	throw 'Use -LlvmMingw to build the launchers, -Arch to run them, or both'
}

if ($LlvmMingw) {
	$binDir = Join-Path (Resolve-Path $LlvmMingw).Path 'bin'
	Build-Launchers x64 $binDir
	Build-Launchers arm64 $binDir
}

if ($Arch) {
	if (-not (Test-Path "$target\$Arch\jre")) {
		Invoke-Program jlink @('--add-modules', 'java.base', '--output', "$target\$Arch\jre")
	}
	foreach ($config in $configs) {
		Test-Launcher $config
	}
	if ($script:failures -gt 0) {
		throw "$($script:failures) checks failed"
	}
	Write-Host 'All checks passed'
}
