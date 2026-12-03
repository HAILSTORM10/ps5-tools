# PS5Tools module loader.
#
# Load order matters: Private first (the FTP session class and the plumbing the
# commands call must exist before any command runs), then the public commands.
# Only the public commands are exported.

$private = Get-ChildItem -LiteralPath "$PSScriptRoot\Private" -Filter '*.ps1' | Sort-Object Name
$public  = Get-ChildItem -LiteralPath "$PSScriptRoot\Public"  -Filter '*.ps1' | Sort-Object Name

foreach ($file in $private) { . $file.FullName }
foreach ($file in $public)  { . $file.FullName }

Export-ModuleMember -Function @($public | ForEach-Object BaseName)
