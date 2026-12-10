# Teste completo numa maquina: retrato antes, instalacao, conferencia depois.
# Uso (de qualquer terminal): powershell -ExecutionPolicy Bypass -File testes\teste-completo.ps1
# Abre uma janela de Administrador (UAC) e grava tudo em testes\resultado.txt.
$aqui = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$($MyInvocation.MyCommand.Path)`"")
    Write-Host 'Janela de Administrador aberta: continue por la.'
    return
}
$verif = Join-Path $aqui 'verificar-isolamento.ps1'
$bat = Get-ChildItem (Split-Path $aqui -Parent) -Filter 'instalar-*.bat' | Where-Object { $_.Name -notmatch '-interno' } | Select-Object -First 1
$saida = Join-Path $aqui 'resultado.txt'
Start-Transcript -Path $saida -Force | Out-Null
try {
    Write-Host "`n===== 1/3 Retrato antes =====" -ForegroundColor Cyan
    & $verif -Antes
    Write-Host "`n===== 2/3 Instalando ($($bat.Name)) =====" -ForegroundColor Cyan
    Write-Host '(anote o ID e a senha no final; a senha nao entra neste resultado)'
    Stop-Transcript | Out-Null
    $p = Start-Process cmd.exe -ArgumentList "/c `"`"$($bat.FullName)`"`"" -Wait -PassThru
    Start-Transcript -Path $saida -Append | Out-Null
    Write-Host "Instalador terminou com codigo $($p.ExitCode)"
    Write-Host "`n===== 3/3 Conferencia depois =====" -ForegroundColor Cyan
    & $verif -Depois
} catch {
    Write-Host "ERRO: $_" -ForegroundColor Red
} finally {
    try { Stop-Transcript | Out-Null } catch {}
}
Write-Host "`nResultado salvo em $saida"
Read-Host 'ENTER para fechar'
