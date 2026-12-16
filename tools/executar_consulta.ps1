<#
.SYNOPSIS
    Executa uma consulta de queries/ (somente leitura) com o calendario de
    feriados informado.

.DESCRIPTION
    O SQL Server nao le arquivos do computador do usuario. Os feriados chegam a
    consulta pelo parametro @Feriados (JSON), o mesmo que o Power BI envia a
    partir da consulta FeriadosTCU do PBIX. O calendario e o mesmo (o do TCU)
    para Virtual TI, Decision, A2B e Protect4.

    Calendario usado:
      padrao               powerbi/FeriadosTCU.m do repositorio (a copia
                           versionada da consulta FeriadosTCU);
      -ArquivoFeriados X   outro calendario: uma consulta .m no formato de
                           FeriadosTCU ou um texto no formato do calendario.
    Nos dois casos o bloco CALENDARIO PADRAO do SQL e REMOVIDO e o calendario
    vai como parametro: substitui o padrao, nunca soma.

    -Avulsa executa o arquivo EXATAMENTE como esta, sem parametro: vale o
    calendario padrao embutido no SQL (o mesmo resultado do SSMS). Serve para
    conferir que a copia embutida equivale a FeriadosTCU.

    Modos de saida:
      -Saida <prefixo>   executa e grava cada resultado em <prefixo>.rsN.csv
      -GerarSql <arq>    nao executa: grava uma copia da consulta com o
                         calendario informado ja declarado, para o SSMS.

.EXAMPLE
    .\tools\executar_consulta.ps1 -Consulta .\queries\consulta_faia_farc.sql -Saida C:\temp\decision_marco

.EXAMPLE
    .\tools\executar_consulta.ps1 -Consulta .\queries\consulta_faia_farc.sql -Saida C:\temp\avulsa -Avulsa
#>
param(
    [Parameter(Mandatory = $true)][string]$Consulta,
    [string]$Saida,
    [string]$GerarSql,
    [string]$ArquivoFeriados,
    [switch]$Avulsa,
    [string]$Servidor = 'bdados-14r',
    [string]$Banco = 'mdb',
    [string]$Separador = ';',
    [int]$TimeoutSegundos = 7200
)
$ErrorActionPreference = 'Stop'
$Ferramentas = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Definition }
. (Join-Path $Ferramentas 'feriados.ps1')
if (-not $ArquivoFeriados) { $ArquivoFeriados = Join-Path $Ferramentas '..\powerbi\FeriadosTCU.m' }

if (-not $Saida -and -not $GerarSql) { throw 'Informe -Saida (executar) ou -GerarSql (gerar arquivo para o SSMS).' }
if ($Avulsa -and $GerarSql) { throw '-Avulsa nao combina com -GerarSql: o proprio arquivo ja roda no SSMS.' }
$caminhoSql = (Resolve-Path -LiteralPath $Consulta).Path
$sqlOriginal = [System.IO.File]::ReadAllText($caminhoSql, [System.Text.Encoding]::UTF8)
$usaCalendario = $sqlOriginal.Contains('@Feriados')
$json = $null
if ($Avulsa) {
    $sql = $sqlOriginal
    Write-Host 'Execucao avulsa: o arquivo como esta (calendario padrao embutido, sem parametro).'
} else {
    $sql = Remove-BlocoCalendario -Sql $sqlOriginal -Origem $caminhoSql
    if ($usaCalendario) {
        $lista = Get-ListaFeriados -Feriados (Read-ArquivoFeriados -Arquivo $ArquivoFeriados)
        $json = ConvertTo-FeriadosJson -Lista $lista
        Write-Host ("Feriados: {0} itens ({1})" -f $lista.Count, (Resolve-Path -LiteralPath $ArquivoFeriados).Path)
    }
}

if ($GerarSql) {
    $cabecalho = @(
        '-- Copia gerada por tools/executar_consulta.ps1 para execucao no SSMS.',
        ('-- Calendario lido de {0} em {1}.' -f $(if ($json) { (Resolve-Path -LiteralPath $ArquivoFeriados).Path } else { '(consulta sem calendario)' }), (Get-Date -Format 'yyyy-MM-dd HH:mm')),
        '-- Nao versionar: gere de novo sempre que o calendario mudar.'
    )
    if ($json) { $cabecalho += ("DECLARE @Feriados nvarchar(max) = N'{0}';" -f $json.Replace("'", "''")) }
    [System.IO.File]::WriteAllText($GerarSql, (($cabecalho + '') -join "`r`n") + $sql, (New-Object System.Text.UTF8Encoding($true)))
    Write-Host "Gerado: $GerarSql"
    exit 0
}

$inv = [System.Globalization.CultureInfo]::InvariantCulture
function Format-Valor($v) {
    if ($v -is [byte[]]) { return '0x' + [System.BitConverter]::ToString($v).Replace('-', '') }
    if ($v -is [datetime]) { return $v.ToString('yyyy-MM-dd HH:mm:ss', $inv) }
    if ($v -is [System.IFormattable]) { return $v.ToString($null, $inv) }
    return "$v"
}
function Format-Campo([string]$s) {
    if ($s.IndexOfAny(($Separador + "`"`r`n").ToCharArray()) -ge 0) { return '"' + $s.Replace('"', '""') + '"' }
    return $s
}

$t0 = Get-Date
$cn = New-Object System.Data.SqlClient.SqlConnection ("Server=$Servidor;Database=$Banco;Integrated Security=SSPI;Connect Timeout=15;Application Name=FAIA-FARC executar_consulta")
$cn.Open()
try {
    $cmd = $cn.CreateCommand()
    $cmd.CommandText = $sql
    $cmd.CommandTimeout = $TimeoutSegundos
    if ($json) {
        $p = $cmd.Parameters.Add('@Feriados', [System.Data.SqlDbType]::NVarChar, -1)
        $p.Value = $json
    }
    $rd = $cmd.ExecuteReader()
    $i = 0
    do {
        if ($rd.FieldCount -eq 0) { continue }
        $i++
        $arq = "$Saida.rs$i.csv"
        $sw = New-Object System.IO.StreamWriter($arq, $false, (New-Object System.Text.UTF8Encoding($true)))
        $sw.WriteLine(((0..($rd.FieldCount - 1) | ForEach-Object { Format-Campo $rd.GetName($_) }) -join $Separador))
        $n = 0
        while ($rd.Read()) {
            $vals = 0..($rd.FieldCount - 1) | ForEach-Object { if ($rd.IsDBNull($_)) { '' } else { Format-Campo (Format-Valor $rd.GetValue($_)) } }
            $sw.WriteLine(($vals -join $Separador))
            $n++
        }
        $sw.Close()
        Write-Host ("  resultado {0}: {1} linhas -> {2}" -f $i, $n, $arq)
    } while ($rd.NextResult())
    $rd.Close()
} finally {
    $cn.Close()
}
Write-Host ("OK em {0}s" -f [int]((Get-Date) - $t0).TotalSeconds)
