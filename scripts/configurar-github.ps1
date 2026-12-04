<#
.SYNOPSIS
  Grava no GitHub os segredos de deploy de um repositório. Rode no seu computador (precisa do gh logado).

.DESCRIPTION
  Nada é impresso nem salvo: a chave privada vai direto do arquivo para o GitHub. A identidade da VPS
  (VPS_KNOWN_HOSTS) é a que o seu computador já confia, em ~/.ssh/known_hosts.

.EXAMPLE
  .\scripts\configurar-github.ps1 -Repo hmarcio2/portfolio-site -Usuario web -Chave $HOME\.ssh\gha_web -VpsHost 203.0.113.10
  .\scripts\configurar-github.ps1 -Repo hmarcio2/portfolio-edge -Usuario deploy -Chave $HOME\.ssh\gha_deploy -VpsHost 203.0.113.10
#>
param(
    [Parameter(Mandatory)][string]$Repo,
    [Parameter(Mandatory)][ValidateSet("web", "deploy")][string]$Usuario,
    [Parameter(Mandatory)][string]$Chave,
    [Parameter(Mandatory)][string]$VpsHost
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path $Chave)) { throw "Chave não encontrada: $Chave" }

$conhecidos = ssh-keygen -F $VpsHost | Where-Object { $_ -notmatch '^#' }
if (-not $conhecidos) { throw "$VpsHost não está no seu known_hosts. Conecte uma vez (ssh) e confira a impressão digital." }

function Set-Segredo([string]$Nome, [string]$Valor) {
    $temp = New-TemporaryFile
    try {
        [IO.File]::WriteAllText($temp, ($Valor -replace "`r", ""))
        cmd /c "gh secret set $Nome -R $Repo < `"$($temp.FullName)`""
        if ($LASTEXITCODE -ne 0) { throw "falhou: gh secret set $Nome" }
    } finally {
        Remove-Item $temp -Force
    }
}

Set-Segredo "VPS_SSH_KEY" ((Get-Content -Raw $Chave) -replace "`r", "")
Set-Segredo "VPS_KNOWN_HOSTS" (($conhecidos -join "`n") + "`n")
Set-Segredo "VPS_HOST" $VpsHost
Set-Segredo "VPS_USER" $Usuario

"Segredos gravados em $Repo."
"Para ligar o deploy:  gh variable set DEPLOY_ENABLED -R $Repo --body true"
