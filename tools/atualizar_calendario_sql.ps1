<#
.SYNOPSIS
    Atualiza o calendario padrao embutido nos SQL de queries/ a partir de
    powerbi/FeriadosTCU.m.

.DESCRIPTION
    Cada consulta de queries/ que usa @Feriados tem um bloco
    "-- >>> CALENDARIO PADRAO" ... "-- <<< CALENDARIO PADRAO" que declara
    @Feriados, para o arquivo rodar sozinho no SQL Server (SSMS). O Power BI e
    o tools/executar_consulta.ps1 removem o bloco e enviam o calendario como
    parametro. Este script reescreve SO o conteudo do bloco, com o calendario
    validado de powerbi/FeriadosTCU.m (ou -ArquivoFeriados). O resto do SQL nao
    muda. SQL que usa @Feriados sem o bloco e erro: o lugar do bloco e decidido
    por quem edita a consulta (antes do primeiro uso de @Feriados).

    Rode depois de alterar a consulta FeriadosTCU de um PBIX e copia-la para
    powerbi/FeriadosTCU.m; tools/verificar_feriados.ps1 acusa bloco desatualizado.

.EXAMPLE
    .\tools\atualizar_calendario_sql.ps1
#>
param([string]$ArquivoFeriados, [switch]$SoConferir)
$ErrorActionPreference = 'Stop'
$Ferramentas = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
. (Join-Path $Ferramentas 'feriados.ps1')
if (-not $ArquivoFeriados) { $ArquivoFeriados = Join-Path $Ferramentas '..\powerbi\FeriadosTCU.m' }
$repo = (Resolve-Path (Join-Path $Ferramentas '..')).Path
$lista = Get-ListaFeriados -Feriados (Read-ArquivoFeriados -Arquivo $ArquivoFeriados)
$fonte = 'powerbi/FeriadosTCU.m'
$bloco = New-BlocoCalendario -Lista $lista -Fonte $fonte
$desatualizados = 0
foreach ($arq in @(Get-ChildItem (Join-Path $repo 'queries') -Filter *.sql | Sort-Object Name)) {
    $sql = [System.IO.File]::ReadAllText($arq.FullName, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
    if (-not $sql.Contains('@Feriados')) { continue }
    $m = [regex]::Matches($sql, (Get-RegexBlocoCalendario))
    if ($m.Count -ne 1) { throw "queries/$($arq.Name): esperado exatamente 1 bloco CALENDARIO PADRAO, ha $($m.Count)." }
    if ($m[0].Value -ceq $bloco) { Write-Host "  em dia: queries/$($arq.Name)"; continue }
    $desatualizados++
    if ($SoConferir) { Write-Host "  DESATUALIZADO: queries/$($arq.Name)"; continue }
    $novo = $sql.Remove($m[0].Index, $m[0].Length).Insert($m[0].Index, $bloco)
    [System.IO.File]::WriteAllText($arq.FullName, $novo, (New-Object System.Text.UTF8Encoding($false)))
    Write-Host "  atualizado: queries/$($arq.Name)"
}
Write-Host ("Calendario: {0} datas de {1}." -f $lista.Count, $fonte)
if ($SoConferir -and $desatualizados -gt 0) { exit 1 }
