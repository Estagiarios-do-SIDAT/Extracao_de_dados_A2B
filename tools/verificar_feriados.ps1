<#
.SYNOPSIS
    Valida o calendario FeriadosTCU e confere a sincronia entre os repositorios.

.DESCRIPTION
    1. Valida powerbi/FeriadosTCU.m (a copia versionada da consulta FeriadosTCU
       dos PBIX; mesmas regras do Power BI: tools/feriados.ps1) e mostra
       quantos feriados fixos (DD-MM) e datas com ano (DD-MM-AAAA) ele tem, por
       secao e por ano. Avisa redundancias que nao mudam o calculo (data com
       ano que cai num feriado fixo).
    2. Confere o calendario padrao embutido em cada queries/*.sql que usa
       @Feriados (bloco CALENDARIO PADRAO): deve existir uma vez e ser igual a
       FeriadosTCU (tools/atualizar_calendario_sql.ps1 corrige).
    3. Compara powerbi/FeriadosTCU.m e tools/*.ps1 com os dos repositorios
       irmaos que usam o calendario (Extracao_de_dados_Virtual, _Decision,
       _A2B, _Protect4 na mesma pasta), se existirem: as copias devem ser
       identicas byte a byte. O COI nao usa o calendario.
    4. Confere se cada powerbi/*.m (consulta do Power BI) corresponde ao
       SQL-fonte indicado no seu cabecalho ("// Fonte SQL: ..."), gerando de
       novo com tools/gerar_powerbi_m.ps1, e se nenhuma consulta le arquivo,
       SharePoint ou endereco web (File.Contents, SharePoint.*, Web.Contents)
       nem usa RangeStart/RangeEnd.
    Termina com codigo 1 se algo nao bater.

.EXAMPLE
    .\tools\verificar_feriados.ps1
#>
param([string]$ArquivoFeriados)
$ErrorActionPreference = 'Stop'
$Ferramentas = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
. (Join-Path $Ferramentas 'feriados.ps1')
if (-not $ArquivoFeriados) { $ArquivoFeriados = Join-Path $Ferramentas '..\powerbi\FeriadosTCU.m' }
$falhas = 0
$repo = (Resolve-Path (Join-Path $Ferramentas '..')).Path
$pasta = Split-Path $repo

# 1. Calendario
$feriados = Read-ArquivoFeriados -Arquivo $ArquivoFeriados
$fixos = @($feriados | Where-Object { $_.Data.Length -eq 5 }).Count
$porAno = @($feriados | Where-Object { $_.Data.Length -eq 10 } | Group-Object { $_.Data.Substring(0, 4) } | Sort-Object Name | ForEach-Object { '{0}: {1}' -f $_.Name, $_.Count }) -join ', '
Write-Host ("Calendario valido: {0} datas ({1} fixas DD-MM, todo ano; datas com ano: {2})" -f $feriados.Count, $fixos, $porAno)
$feriados | Group-Object Secao | ForEach-Object { Write-Host ("  secao '{0}': {1}" -f $_.Name, $_.Count) }
foreach ($a in (Get-AvisosFeriados -Feriados $feriados)) { Write-Host "  AVISO: $a" }
$jsonCalendario = ConvertTo-FeriadosJson -Lista (Get-ListaFeriados -Feriados $feriados)

# 2. Calendario padrao embutido nos SQL
foreach ($arq in @(Get-ChildItem (Join-Path $repo 'queries') -Filter *.sql -ErrorAction SilentlyContinue | Sort-Object Name)) {
    $sql = [System.IO.File]::ReadAllText($arq.FullName, [System.Text.Encoding]::UTF8)
    if (-not $sql.Contains('@Feriados')) { continue }
    try { [void](Remove-BlocoCalendario -Sql $sql -Origem $arq.Name) } catch { Write-Host "  ERRO: $($_.Exception.Message)"; $falhas++; continue }
    $json = Get-JsonBlocoCalendario -Sql $sql -Origem $arq.Name
    $itensBloco = New-Object System.Collections.Generic.List[object]
    foreach ($x in (ConvertFrom-Json $json)) { $itensBloco.Add([pscustomobject]@{ data = $x.data; descricao = $x.descricao }) }
    $normal = ConvertTo-FeriadosJson -Lista $itensBloco.ToArray()
    if ($normal -cne $jsonCalendario) { Write-Host "  DESATUALIZADO: calendario padrao de queries/$($arq.Name) (rode tools\atualizar_calendario_sql.ps1)"; $falhas++ }
    else { Write-Host "  calendario padrao em dia: queries/$($arq.Name)" }
}

# 3. Sincronia com os repositorios irmaos
function Get-Hash([string]$f) { (Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash }
$compartilhados = @('powerbi\FeriadosTCU.m') + @(Get-ChildItem (Join-Path $repo 'tools') -Filter *.ps1 | ForEach-Object { "tools\$($_.Name)" })
$irmaos = @(Get-ChildItem $pasta -Directory -Filter 'Extracao_de_dados_*' |
    Where-Object { $_.FullName -ne $repo -and @('Extracao_de_dados_Virtual', 'Extracao_de_dados_Decision', 'Extracao_de_dados_A2B', 'Extracao_de_dados_Protect4') -contains $_.Name })
$antes = $falhas
foreach ($rel in $compartilhados) {
    $h = Get-Hash (Join-Path $repo $rel)
    foreach ($ir in $irmaos) {
        $outro = Join-Path $ir.FullName $rel
        if (-not (Test-Path -LiteralPath $outro)) { Write-Host "  DIFERENTE: $rel nao existe em $($ir.Name)"; $falhas++ }
        elseif ((Get-Hash $outro) -ne $h) { Write-Host "  DIFERENTE: $rel em $($ir.Name)"; $falhas++ }
    }
}
Write-Host ("Sincronia com {0} repositorio(s) irmao(s): {1}" -f $irmaos.Count, $(if ($falhas -eq $antes) { 'OK' } else { 'FALHOU' }))

# 4. Consultas do Power BI
$mArquivos = @(Get-ChildItem (Join-Path $repo 'powerbi') -Filter *.m | Where-Object { $_.Name -ne 'FeriadosTCU.m' })
if ($mArquivos.Count -eq 0) { Write-Host '  FALTA: nenhum powerbi/*.m'; $falhas++ }
foreach ($mArq in $mArquivos) {
    $atual = [System.IO.File]::ReadAllText($mArq.FullName, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
    $codigo = (@($atual -split "`n" | Where-Object { $_ -notmatch '^\s*//' })) -join "`n"
    foreach ($proibido in @('File.Contents', 'SharePoint.', 'Web.Contents', 'Folder.', 'RangeStart', 'RangeEnd')) {
        if ($codigo.Contains($proibido)) { Write-Host "  PROIBIDO: $($mArq.Name) usa $proibido"; $falhas++ }
    }
    $fonte = [regex]::Match($atual, '(?m)^// Fonte SQL: (.+?)\s*$')
    if (-not $fonte.Success) { Write-Host "  SEM FONTE: $($mArq.Name) (cabecalho '// Fonte SQL:' ausente)"; $falhas++; continue }
    $rel = $fonte.Groups[1].Value
    $sqlFonte = Join-Path $repo $rel.Replace('/', '\')
    if (-not (Test-Path -LiteralPath $sqlFonte)) { Write-Host "  FALTA SQL-fonte de $($mArq.Name): $rel"; $falhas++; continue }
    $esperado = (& (Join-Path $Ferramentas 'gerar_powerbi_m.ps1') -Consulta $sqlFonte -SomenteTexto).Replace("`r`n", "`n")
    if ($atual -ne $esperado) {
        Write-Host "  DESATUALIZADO: $($mArq.Name) (rode tools\gerar_powerbi_m.ps1 -Consulta $rel -Saida powerbi\$($mArq.Name))"; $falhas++
    } else { Write-Host "  em dia: $($mArq.Name) <- $rel $(if ($atual.Contains('FeriadosTCU')) { '(com FeriadosTCU)' } else { '(sem calendario)' })" }
}
if ($falhas -gt 0) { Write-Host "Verificacao: $falhas problema(s)."; exit 1 }
Write-Host 'Verificacao: tudo certo.'
